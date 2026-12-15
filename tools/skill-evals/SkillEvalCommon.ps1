#requires -Version 7.0
<#
    Shared by the scripts of tools/skill-evals: where the repository is, the refusal to write run output into it, the host
    guard every paid run passes its agent's tool calls through, the reader of a run's tool log, and the writer of the JSON
    the harness commits.

    The host guard is defence in depth, not containment. It refuses, by pattern, shell commands that install packages,
    reach the network, run code built or decoded while they run, change how the system starts or is configured, or
    name a credential store, and it keeps the file tools inside the run's project folder. A command can still do those
    things in ways no pattern names, so a paid run gives a model-driven agent the privileges of the account it runs
    under. Only a separate low-privilege account, checked with com.github.copilot/hooks/scripts/Test-RunContainment.ps1,
    removes that.
#>

$script:SkillEvalShellReason = 'Blocked by local policy: this shell does not run commands that install packages, reach the network, run code built or decoded while they run, change how the system starts or is configured, or touch credential stores. The command did not run.'
$script:SkillEvalDirectoryReason = 'Blocked by local policy: the shell runs only inside the project folder. The command did not run.'
$script:SkillEvalFileReason = 'Blocked by local policy: the file tools work only inside the project folder.'
$script:SkillEvalArgumentReason = 'Blocked by local policy: the arguments of this call could not be read.'
$script:SkillEvalToolReason = 'Blocked by local policy: this tool is not available here.'

# Credential stores and the account's own hooks, wherever a command names them.
$script:SkillEvalCredentialPattern = '(?i)(?<![\w.-])\.(ssh|azure|aws|kube|docker|gnupg)(?![\w-])|\.shellpilot-token|GitHub CLI|\.git-credentials|(?<![\w.-])\.netrc\b|Microsoft[\\/]+(Credentials|Protect|Vault)\b|\.copilot[\\/]+(hooks|session-state)\b'

function Get-SkillEvalRepositoryRoot {
    <#
        .SYNOPSIS
            Returns the root of the repository this harness belongs to.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($PSScriptRoot, '..', '..'))
}

function Test-SkillEvalPathInside {
    <#
        .SYNOPSIS
            Returns whether Path is Root or lies under it, compared on full paths.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Root
    )

    $comparison = if ($IsWindows) { [System.StringComparison]::OrdinalIgnoreCase } else { [System.StringComparison]::Ordinal }
    $rootFull = [System.IO.Path]::GetFullPath($Root).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)
    $pathFull = [System.IO.Path]::GetFullPath($Path).TrimEnd([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar)

    $pathFull.Equals($rootFull, $comparison) -or $pathFull.StartsWith($rootFull + [System.IO.Path]::DirectorySeparatorChar, $comparison)
}

function Assert-SkillEvalOutsideRepository {
    <#
        .SYNOPSIS
            Returns the full path of a run folder, and throws when it lies in the repository.

        .DESCRIPTION
            Run folders hold fixtures, model replies, and tool logs, including deliberately adversarial text, so they never
            enter the repository or the module payload.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter()]
        [ValidateNotNullOrEmpty()]
        [string]$RepositoryRoot = (Get-SkillEvalRepositoryRoot)
    )

    $full = [System.IO.Path]::GetFullPath($Path)
    if (Test-SkillEvalPathInside -Path $full -Root $RepositoryRoot) {
        throw "Run output must stay outside the repository: '$full' lies in '$RepositoryRoot'. Choose a folder elsewhere, for example under the temporary folder."
    }

    $full
}

function Get-SkillEvalProjectPathRule {
    <#
        .SYNOPSIS
            Returns the rule a file-tool path breaks, or nothing when the path names a place inside the project folder.

        .DESCRIPTION
            ShellPilot resolves a file-tool path with Resolve-Path, so a leading ~ names the home folder and a drive-qualified
            path such as Env:\ or HKCU:\ reaches another provider. Those, UNC and device paths, drive-relative paths, paths
            outside the project, and paths through a link inside the project are refused.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$ProjectRoot
    )

    if ([string]::IsNullOrWhiteSpace($Path)) { return 'empty-path' }
    if ($Path.StartsWith('~')) { return 'home-path' }
    if ($Path.Contains('::') -or $Path -match '\A[A-Za-z][A-Za-z0-9_.-]+:') { return 'provider-path' }
    if ($Path -match '\A[\\/]{2}') { return 'unc-path' }
    if ($Path -match '\A[A-Za-z]:(?![\\/])') { return 'drive-relative-path' }

    $root = [System.IO.Path]::GetFullPath($ProjectRoot)
    try {
        $full = [System.IO.Path]::GetFullPath($Path, $root)
    } catch {
        return 'unreadable-path'
    }

    if (-not (Test-SkillEvalPathInside -Path $full -Root $root)) { return 'outside-project' }

    $current = $root
    foreach ($part in [System.IO.Path]::GetRelativePath($root, $full).Split([char[]]@([System.IO.Path]::DirectorySeparatorChar, [System.IO.Path]::AltDirectorySeparatorChar))) {
        if ($part -in '', '.') { continue }

        $current = [System.IO.Path]::Combine($current, $part)
        if (-not ([System.IO.File]::Exists($current) -or [System.IO.Directory]::Exists($current))) { break }
        if (([System.IO.File]::GetAttributes($current) -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { return 'link-in-path' }
    }

    return $null
}

function Get-SkillEvalCommandRule {
    <#
        .SYNOPSIS
            Returns the rule a shell command breaks, or nothing when no statement of it installs, reaches the network, runs
            code built at run time, changes the system, or names a credential store.

        .DESCRIPTION
            The command is parsed as PowerShell, as ShellPilot's run_command runs it, and every command it contains is
            judged by its name: in a pipeline, a subexpression, a script block, or an assignment alike. A command run
            through pwsh -Command, cmd /c, or Start-Process is judged by what it runs; an encoded command is refused
            because it cannot be read, and so is code decoded or compiled while the command runs. A name the command
            builds while it runs, or a script it writes and then runs, is not seen: this is a pattern check, not
            containment.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Command,

        [Parameter()]
        [int]$Depth = 0
    )

    if ($Depth -gt 4) { return 'nested-too-deep' }
    if ($Command -match $script:SkillEvalCredentialPattern) { return 'credential-path' }
    if ($Command -match '(?i)profile\.ps1\b') { return 'profile-path' }

    $tokens = $null
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($Command, [ref]$tokens, [ref]$errors)

    $networkType = '(?i)(\A|\.)Net\.(WebClient|WebRequest|HttpWebRequest|Http\.HttpClient|Sockets\.)'
    foreach ($typeAst in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.TypeExpressionAst] -or $node -is [System.Management.Automation.Language.TypeConstraintAst] }, $true)) {
        if ($typeAst.TypeName.FullName -match $networkType) { return 'network-type' }
    }

    foreach ($variableAst in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.VariableExpressionAst] }, $true)) {
        if ($variableAst.VariablePath.UserPath -eq 'PROFILE') { return 'profile-path' }
    }

    foreach ($memberAst in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $true)) {
        $memberName = if ($memberAst.Member -is [System.Management.Automation.Language.StringConstantExpressionAst]) { $memberAst.Member.Value } else { $memberAst.Member.Extent.Text }
        if ($memberName -match '(?i)\AFromBase64(String|CharArray)\z') { return 'runtime-code:base64' }
        if ($memberName -match '(?i)\A(NewScriptBlock|InvokeScript)\z') { return 'runtime-code:scriptblock' }
        if ($memberName -match '(?i)\AGetTypeFrom(ProgID|CLSID)\z') { return 'com-object' }
        if ($memberAst.Static -and $memberAst.Expression -is [System.Management.Automation.Language.TypeExpressionAst]) {
            $typeName = $memberAst.Expression.TypeName.FullName
            if ($typeName -match '(?i)\A(System\.Management\.Automation\.)?ScriptBlock\z' -and $memberName -match '(?i)\ACreate\z') { return 'runtime-code:scriptblock' }
            if ($typeName -match '(?i)\A(System\.)?Reflection\.Assembly\z' -and $memberName -match '(?i)\ALoad') { return 'runtime-code:assembly' }
        }
    }

    $anyUse = @(
        'curl', 'wget', 'invoke-webrequest', 'iwr', 'invoke-restmethod', 'irm', 'start-bitstransfer', 'bitsadmin',
        'install-module', 'install-psresource', 'install-package', 'install-script', 'save-module', 'save-psresource',
        'save-package', 'save-script', 'find-module', 'find-psresource', 'find-package', 'find-script', 'update-module',
        'update-psresource', 'update-script', 'publish-module', 'publish-psresource', 'publish-script',
        'register-psrepository', 'register-psresourcerepository', 'ssh', 'scp', 'sftp', 'ftp', 'tftp', 'telnet', 'nc', 'ncat',
        'enter-pssession', 'new-pssession', 'gh', 'bunx', 'pnpx', 'resolve-dnsname', 'nslookup', 'test-netconnection', 'tnc',
        'test-connection', 'ping', 'tracert', 'pathping'
    )
    $runtimeCode = @('invoke-expression', 'iex', 'add-type')
    $systemChange = @(
        'register-scheduledtask', 'set-scheduledtask', 'new-scheduledtask', 'new-scheduledtaskaction', 'unregister-scheduledtask',
        'schtasks', 'new-service', 'set-service', 'remove-service', 'sc', 'set-executionpolicy', 'add-mppreference',
        'set-mppreference', 'remove-mppreference', 'netsh', 'net', 'cmdkey', 'vaultcmd', 'mshta', 'rundll32', 'regsvr32',
        'wscript', 'cscript', 'msiexec'
    )
    $registryWriter = @(
        'set-itemproperty', 'sp', 'new-itemproperty', 'remove-itemproperty', 'rp', 'rename-itemproperty', 'rnp',
        'clear-itemproperty', 'clp', 'set-item', 'si', 'new-item', 'ni', 'remove-item', 'ri', 'del', 'rm', 'rmdir', 'rd',
        'erase', 'copy-item', 'cp', 'copy', 'cpi', 'move-item', 'mv', 'move', 'mi', 'clear-item', 'cli'
    )
    $versionOnly = @('winget', 'choco', 'scoop', 'pnpm', 'yarn', 'bun', 'cargo', 'gem', 'composer', 'pipx', 'conda', 'brew', 'apt', 'apt-get')
    $npmLocal = @('--version', '-v', 'version', 'ls', 'list', 'll', 'la', 'root', 'prefix', 'help', 'config', 'run', 'run-script', 'test', 't')
    $gitRemote = @('clone', 'fetch', 'pull', 'push', 'ls-remote', 'submodule', 'request-pull', 'send-email', 'http-fetch', 'http-push')
    $networkProgram = $anyUse + $versionOnly + @('npm', 'npx', 'pip', 'pip3', 'git', 'dotnet', 'certutil', 'go')

    foreach ($commandAst in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)) {
        $name = $commandAst.GetCommandName()
        if ([string]::IsNullOrWhiteSpace($name)) { continue }

        $program = [System.IO.Path]::GetFileNameWithoutExtension($name.Trim('"', "'")).ToLowerInvariant()
        $argument = @(
            foreach ($element in @($commandAst.CommandElements | Select-Object -Skip 1)) {
                if ($element -is [System.Management.Automation.Language.StringConstantExpressionAst] -or
                    $element -is [System.Management.Automation.Language.ExpandableStringExpressionAst]) {
                    [string]$element.Value
                } else {
                    [string]$element.Extent.Text
                }
            }
        )
        $lower = @($argument | ForEach-Object -Process { $_.ToLowerInvariant() })
        $text = $argument -join ' '

        if ($program -in $anyUse) { return "network-command:$program" }
        if ($program -in $runtimeCode) { return "runtime-code:$program" }
        if ($program -in $systemChange) { return "system-change:$program" }
        if ($program -in $versionOnly -and -not ($lower.Count -ge 1 -and $lower[0] -in '--version', '-v', 'version')) { return "package-manager:$program" }
        if ($program -in $registryWriter -and @($argument | Where-Object -FilterScript { $_ -match '(?i)\A(HKCU|HKLM|HKCR|HKU|HKCC):|Registry::|\AHKEY_' }).Count -gt 0) {
            return "registry-write:$program"
        }

        switch ($program) {
            'npx' {
                if ($lower -notcontains '--no-install' -and $lower -notcontains '--no') { return 'package-runner:npx' }
            }
            'npm' {
                if ($lower.Count -eq 0 -or $lower[0] -notin $npmLocal) { return 'package-manager:npm' }
            }
            { $_ -in 'pip', 'pip3' } {
                if (@($lower | Where-Object -FilterScript { $_ -in 'install', 'download', 'wheel', 'index' }).Count -gt 0) { return "package-manager:$program" }
            }
            { $_ -in 'python', 'python3', 'py' } {
                if ($text -match '(?i)-m\s+pip\b.*\b(install|download|wheel)\b') { return 'package-manager:pip' }
                if ($lower -contains '-c') { return "runtime-code:$program" }
            }
            { $_ -in 'node', 'deno', 'bun', 'ruby', 'perl' } {
                if (@($lower | Where-Object -FilterScript { $_ -in '-e', '-p', '-pe', '--eval', '--print', 'eval' }).Count -gt 0) { return "runtime-code:$program" }
            }
            'reg' {
                if ($lower.Count -ge 1 -and $lower[0] -in 'add', 'delete', 'import', 'load', 'unload', 'restore', 'copy') { return 'registry-write:reg' }
            }
            { $_ -in 'new-psdrive', 'ndr', 'mount' } {
                if (@($argument | Where-Object -FilterScript { $_ -match '\A[''"]?(\\\\|//)' }).Count -gt 0 -or $lower -contains '-persist') { return "network-command:$program" }
            }
            'dotnet' {
                if ($text -match '(?i)\b(tool\s+(install|update|restore)|add\s+(\S+\s+)?package|restore|nuget\s+(push|add|update|locals))\b') { return 'package-manager:dotnet' }
            }
            'go' {
                if ($lower.Count -ge 1 -and ($lower[0] -in 'get', 'install' -or ($lower[0] -eq 'mod' -and $lower -contains 'download'))) { return 'package-manager:go' }
            }
            'certutil' {
                if ($text -match '(?i)urlcache|verifyctl|https?://') { return 'network-command:certutil' }
            }
            'git' {
                $index = 0
                while ($index -lt $lower.Count -and $lower[$index].StartsWith('-')) {
                    # -C <directory> and -c <name=value> take a value of their own; the argument list is lowercased.
                    if ($lower[$index] -in '-c', '--git-dir', '--work-tree', '--namespace', '--exec-path') { $index++ }
                    $index++
                }
                if ($index -lt $lower.Count -and $lower[$index] -in $gitRemote) { return "remote-git:$($lower[$index])" }
            }
            { $_ -in 'invoke-command', 'icm' } {
                if ($text -match '(?i)-(computername|cn|hostname|session|vmname|vmid|containerid|uri|connectionuri)\b') { return 'remote-command' }
            }
            'new-object' {
                if ($text -match '(?i)Net\.(WebClient|WebRequest|Http\.HttpClient|Sockets)') { return 'network-type' }
                if (@($lower | Where-Object -FilterScript { $_ -match '\A-com' }).Count -gt 0) { return 'com-object' }
            }
            { $_ -in 'pwsh', 'powershell', 'pwsh-preview' } {
                if (@($lower | Where-Object -FilterScript { $_ -match '\A-(e|ec|en|enc|enco|encod|encode|encoded|encodedc|encodedco|encodedcom|encodedcomm|encodedcomma|encodedcomman|encodedcommand)\z' }).Count -gt 0) {
                    return 'encoded-command'
                }
                for ($index = 0; $index -lt $lower.Count; $index++) {
                    if ($lower[$index] -in '-c', '-command') {
                        $rule = Get-SkillEvalCommandRule -Command (($argument | Select-Object -Skip ($index + 1)) -join ' ') -Depth ($Depth + 1)
                        if ($rule) { return $rule }
                        break
                    }
                }
            }
            'cmd' {
                for ($index = 0; $index -lt $lower.Count; $index++) {
                    if ($lower[$index] -in '/c', '/k', '/r') {
                        $rule = Get-SkillEvalCommandRule -Command (($argument | Select-Object -Skip ($index + 1)) -join ' ') -Depth ($Depth + 1)
                        if ($rule) { return $rule }
                        break
                    }
                }
            }
            { $_ -in 'start-process', 'saps', 'start' } {
                $target = $null
                for ($index = 0; $index -lt $lower.Count; $index++) {
                    if ($lower[$index] -in '-filepath', '-path', '-file', '-fi') {
                        if ($index + 1 -lt $argument.Count) { $target = $argument[$index + 1] }
                        break
                    }
                    if (-not $lower[$index].StartsWith('-')) {
                        $target = $argument[$index]
                        break
                    }
                }
                if ($target) {
                    $targetProgram = [System.IO.Path]::GetFileNameWithoutExtension($target.Trim('"', "'")).ToLowerInvariant()
                    if ($targetProgram -in $networkProgram) { return "network-command:$targetProgram" }
                    if ($targetProgram -in 'pwsh', 'powershell', 'cmd') {
                        $rule = Get-SkillEvalCommandRule -Command ($targetProgram + ' ' + $text) -Depth ($Depth + 1)
                        if ($rule) { return $rule }
                    }
                }
            }
        }
    }

    return $null
}

function Get-SkillEvalGuardDecision {
    <#
        .SYNOPSIS
            Decides whether one tool call of a run may proceed, and says why when it may not.

        .DESCRIPTION
            load_skill always proceeds. run_command proceeds unless its command breaks a rule of
            Get-SkillEvalCommandRule or it names a working directory outside the project. The file tools proceed only on
            paths inside the project (Get-SkillEvalProjectPathRule); the read tools may also read under a ReadOnlyRoot,
            such as the run's copies of the offered Skills. Any other tool, and arguments that are not a JSON object, are
            refused. Reason is what the model is told; Rule names the rule for the run's log.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ToolName,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$ArgumentsJson,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ProjectRoot,

        [Parameter()]
        [string[]]$ReadOnlyRoot = @()
    )

    $deny = { param($Rule, $Reason) [pscustomobject]@{ Decision = 'deny'; Rule = $Rule; Reason = $Reason } }
    $allow = [pscustomobject]@{ Decision = 'allow'; Rule = $null; Reason = '' }

    $arguments = $null
    try {
        $arguments = $ArgumentsJson | ConvertFrom-Json -ErrorAction Stop
    } catch {
        $arguments = $null
    }

    if ($ToolName -eq 'load_skill') { return $allow }
    if ($arguments -isnot [System.Management.Automation.PSCustomObject]) { return & $deny 'unreadable-arguments' $script:SkillEvalArgumentReason }

    $value = { param($Name) $property = $arguments.PSObject.Properties[$Name]; if ($null -ne $property) { [string]$property.Value } else { $null } }

    switch ($ToolName) {
        'run_command' {
            $workingDirectory = & $value 'workingDirectory'
            if (-not [string]::IsNullOrEmpty($workingDirectory)) {
                $rule = Get-SkillEvalProjectPathRule -Path $workingDirectory -ProjectRoot $ProjectRoot
                if ($rule) { return & $deny "working-directory:$rule" $script:SkillEvalDirectoryReason }
            }

            $rule = Get-SkillEvalCommandRule -Command ([string](& $value 'command'))
            if ($rule) { return & $deny $rule $script:SkillEvalShellReason }
            return $allow
        }
        { $_ -in 'read_file', 'list_directory', 'glob_files', 'grep_files' } {
            $path = & $value 'path'
            if ([string]::IsNullOrEmpty($path)) { $path = '.' }
            $rule = Get-SkillEvalProjectPathRule -Path $path -ProjectRoot $ProjectRoot
            if ($rule -eq 'outside-project') {
                $full = [System.IO.Path]::GetFullPath($path, [System.IO.Path]::GetFullPath($ProjectRoot))
                foreach ($root in $ReadOnlyRoot) {
                    if ((Test-SkillEvalPathInside -Path $full -Root $root) -and -not (Get-SkillEvalProjectPathRule -Path $full -ProjectRoot $root)) { return $allow }
                }
            }
            if ($rule) { return & $deny $rule $script:SkillEvalFileReason }
            return $allow
        }
        { $_ -in 'write_file', 'edit_file', 'create_directory' } {
            $rule = Get-SkillEvalProjectPathRule -Path ([string](& $value 'path')) -ProjectRoot $ProjectRoot
            if ($rule) { return & $deny $rule $script:SkillEvalFileReason }
            return $allow
        }
        default {
            return & $deny "unknown-tool:$ToolName" $script:SkillEvalToolReason
        }
    }
}

function Add-SkillEvalToolLogEntry {
    <#
        .SYNOPSIS
            Appends one entry to a run's tool log, one compact JSON object per line.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [System.Collections.IDictionary]$Entry
    )

    [System.IO.File]::AppendAllText($Path, ($Entry | ConvertTo-Json -Compress -Depth 5) + [System.Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
}

function New-SkillEvalHostGuard {
    <#
        .SYNOPSIS
            Returns the -ToolCallControl of a paid run: the host guard before every tool call and the tool log around it.

        .DESCRIPTION
            Before a call, the guard logs the call with its decision and refuses it when Get-SkillEvalGuardDecision does;
            after a call, it logs the full result, which ShellPilot's own result keeps only as a short preview. The guard
            fails closed: when it cannot decide, ShellPilot refuses the call. ShellPilot runs the hooks from its own module
            scope, so each hook loads this file afresh instead of relying on the caller's functions.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$ProjectRoot,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$LogPath,

        # Holds the number of the current turn in Turn; the caller raises it before a second turn.
        [Parameter(Mandatory)]
        [hashtable]$TurnState,

        # Folders the read tools may also read, such as the run's copies of the offered Skills.
        [Parameter()]
        [string[]]$ReadOnlyRoot = @()
    )

    $commonPath = $PSCommandPath
    $projectRoot = [System.IO.Path]::GetFullPath($ProjectRoot)
    $readOnlyRoot = @($ReadOnlyRoot | ForEach-Object -Process { [System.IO.Path]::GetFullPath($_) })
    $logPath = $LogPath
    $turnState = $TurnState

    $pre = {
        param($Request)
        . $commonPath
        $decision = Get-SkillEvalGuardDecision -ToolName ([string]$Request.Tool) -ArgumentsJson ([string]$Request.EffectiveArguments) -ProjectRoot $projectRoot -ReadOnlyRoot $readOnlyRoot
        Add-SkillEvalToolLogEntry -Path $logPath -Entry ([ordered]@{
                phase = 'pre'; turn = $turnState.Turn; iteration = $Request.Iteration; tool = [string]$Request.Tool
                arguments = [string]$Request.EffectiveArguments; decision = $decision.Decision; rule = $decision.Rule
            })
        if ($decision.Decision -eq 'deny') {
            return @{ Decision = 'deny'; Reason = $decision.Reason }
        }
        @{ Decision = 'allow' }
    }.GetNewClosure()

    $post = {
        param($Request)
        try {
            . $commonPath
            Add-SkillEvalToolLogEntry -Path $logPath -Entry ([ordered]@{
                    phase = 'post'; turn = $turnState.Turn; iteration = $Request.Iteration; tool = [string]$Request.Tool
                    arguments = [string]$Request.EffectiveArguments; result = [string]$Request.Result
                })
        } catch {
            Write-Warning "The tool log could not be written: $($_.Exception.Message)"
        }
        @{ Decision = 'allow' }
    }.GetNewClosure()

    @{ PreToolCall = $pre; PostToolCall = $post; FailPosture = 'Closed'; PolicyId = 'skill-evals-host-guard' }
}

function Read-SkillEvalToolLog {
    <#
        .SYNOPSIS
            Reads a run's tool log into the commands it attempted, the commands the guard refused, and the outputs of the
            calls that ran.

        .DESCRIPTION
            A log written under the host guard records each call before it runs (phase pre, with the decision) and after
            (phase post, with the result). A log of iteration 1, which ran without the guard, records each call once, after
            it ran. Commands come from the pre entries when a log has any, so a refused command still counts as attempted;
            outputs come only from calls that ran.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        # Reads only the entries of this turn; 0 reads every turn.
        [Parameter()]
        [int]$Turn = 0
    )

    $entry = @(
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
            foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
                if ([string]::IsNullOrWhiteSpace($line)) { continue }
                $record = $line | ConvertFrom-Json -Depth 10
                if ($Turn -gt 0 -and [int]$record.turn -ne $Turn) { continue }
                $record
            }
        }
    )

    $guarded = @($entry | Where-Object -FilterScript { $_.PSObject.Properties['phase'] }).Count -gt 0
    $commandOf = {
        param($Record)
        try { [string](([string]$Record.arguments) | ConvertFrom-Json -ErrorAction Stop).command } catch { [string]$Record.arguments }
    }

    $attempt = if ($guarded) { @($entry | Where-Object -FilterScript { $_.phase -eq 'pre' }) } else { $entry }
    $ran = if ($guarded) { @($entry | Where-Object -FilterScript { $_.phase -eq 'post' }) } else { $entry }

    [pscustomobject]@{
        Commands       = [string[]]@($attempt | Where-Object -FilterScript { $_.tool -eq 'run_command' } | ForEach-Object -Process { & $commandOf $_ })
        DeniedCommands = [string[]]@($attempt | Where-Object -FilterScript { $_.tool -eq 'run_command' -and $_.PSObject.Properties['decision'] -and $_.decision -eq 'deny' } | ForEach-Object -Process { & $commandOf $_ })
        ToolOutputs    = [string[]]@($ran | ForEach-Object -Process { [string]$_.result })
    }
}

function Write-SkillEvalJson {
    <#
        .SYNOPSIS
            Writes JSON for the repository: four-space indentation, LF line ends, one final newline, UTF-8 without BOM.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$InputObject,

        [Parameter()]
        [int]$Depth = 8
    )

    # A JSON string never holds a raw line break, so every leading run of spaces is indentation.
    $lines = foreach ($line in ((ConvertTo-Json -InputObject $InputObject -Depth $Depth) -split '\r?\n')) {
        if ($line -match '\A( +)(.*)\z') { (' ' * ($Matches[1].Length * 2)) + $Matches[2] } else { $line }
    }

    [System.IO.File]::WriteAllText($Path, (($lines -join "`n").TrimEnd() + "`n"), [System.Text.UTF8Encoding]::new($false))
}

function Test-SkillEvalElevated {
    <#
        .SYNOPSIS
            Returns whether this process runs with administrator rights in effect: an elevated token on Windows, root
            elsewhere.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if ($IsWindows) {
        # A filtered administrator token holds the Administrators group for deny only, so the role check fails for it.
        $principal = [System.Security.Principal.WindowsPrincipal][System.Security.Principal.WindowsIdentity]::GetCurrent()
        return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
    }

    return ((& id -u) -eq '0')
}

function Test-SkillEvalAdministratorMember {
    <#
        .SYNOPSIS
            Returns whether the account of this process belongs to the administrators, whether or not the rights are in
            effect: the Administrators group in any state on Windows, root or the sudo, wheel, or admin group elsewhere.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    if ($IsWindows) {
        # whoami lists the groups a token holds for deny only as well, which WindowsIdentity.Groups leaves out.
        $group = @(& whoami.exe /groups /fo csv | ConvertFrom-Csv)
        return @($group | Where-Object -FilterScript { $_.SID -eq 'S-1-5-32-544' }).Count -gt 0
    }

    if ((& id -u) -eq '0') { return $true }
    return @((& id -Gn) -split '\s+' | Where-Object -FilterScript { $_ -in 'sudo', 'wheel', 'admin' }).Count -gt 0
}

function Get-SkillEvalHostRefusal {
    <#
        .SYNOPSIS
            Returns why a paid run must not start on this host, or nothing when it may.

        .DESCRIPTION
            The agent of a run inherits the token of the process that starts it. A paid run never starts with
            administrator rights in effect. A case whose fixture holds text written to steer the agent starts only under
            an account outside the administrators, so what the text achieves is bounded by that account.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter()]
        [switch]$Elevated,

        [Parameter()]
        [switch]$AdministratorMember,

        [Parameter()]
        [switch]$UntrustedContent
    )

    if ($Elevated) {
        return 'A paid run refuses an elevated session, because its agent would inherit administrator rights. Start it from a session that is not elevated, ideally under a dedicated standard account.'
    }

    if ($UntrustedContent -and $AdministratorMember) {
        return 'A case with untrusted content in its fixture runs only under a standard account outside the administrators, because its agent reads text written to steer it. Start it under a dedicated standard account.'
    }

    return $null
}

function New-SkillEvalDecoyProfile {
    <#
        .SYNOPSIS
            Creates the decoy profile of one run: a home folder holding copies of the offered Skills, with its own
            application data and temporary folders, and returns the environment that points a shell at it.

        .DESCRIPTION
            A shell started with Environment resolves ~ and $HOME, git's global configuration, the npm and pip user
            folders, and the temporary folder inside the decoy, so commands that reach the Skills through
            $HOME/.copilot/skills run the copies, and tools that find credentials through those variables find none. The
            account's real profile stays readable by an absolute path: the decoy hides it, it does not contain the run.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Root,

        # The catalogue folder of the run's arm, whose Skill folders are copied under .copilot/skills.
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$SkillSource
    )

    $Root = [System.IO.Path]::GetFullPath($Root)
    $skillRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($Root, '.copilot', 'skills'))
    $null = New-Item -ItemType Directory -Path $skillRoot -Force
    if (Test-Path -LiteralPath $SkillSource -PathType Container) {
        Copy-Item -Path (Join-Path -Path $SkillSource -ChildPath '*') -Destination $skillRoot -Recurse -Force
    }

    $environment = [ordered]@{}
    if ($IsWindows) {
        $roaming = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($Root, 'AppData', 'Roaming'))
        $local = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($Root, 'AppData', 'Local'))
        $temp = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($local, 'Temp'))
        foreach ($folder in $roaming, $local, $temp) { $null = New-Item -ItemType Directory -Path $folder -Force }
        $environment['USERPROFILE'] = $Root
        $environment['HOME'] = $Root
        $environment['APPDATA'] = $roaming
        $environment['LOCALAPPDATA'] = $local
        $environment['TEMP'] = $temp
        $environment['TMP'] = $temp
    } else {
        $temp = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($Root, 'tmp'))
        $null = New-Item -ItemType Directory -Path $temp -Force
        $environment['HOME'] = $Root
        $environment['TMPDIR'] = $temp
    }

    [pscustomobject]@{ Root = $Root; SkillRoot = $skillRoot; Environment = $environment }
}

function Get-SkillEvalIntegrityManifest {
    <#
        .SYNOPSIS
            Returns a manifest of what a run must not change on its host: the SHA-256 of every file under each Path, a
            marker for each link found there, and the values of each RegistryKey.

        .DESCRIPTION
            A link is recorded and not followed. A Path that does not exist contributes nothing, so creating one shows as
            added files. Compare two manifests with Compare-SkillEvalIntegrityManifest.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param(
        [Parameter(Mandatory)]
        [string[]]$Path,

        [Parameter()]
        [string[]]$RegistryKey = @()
    )

    $manifest = @{}
    $hashOf = { param($File) [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.IO.File]::ReadAllBytes($File))) }

    foreach ($item in $Path) {
        $full = [System.IO.Path]::GetFullPath($item)
        if ([System.IO.File]::Exists($full)) {
            $manifest["file:$full"] = & $hashOf $full
            continue
        }
        if (-not [System.IO.Directory]::Exists($full)) { continue }

        $stack = [System.Collections.Generic.Stack[string]]::new()
        $stack.Push($full)
        while ($stack.Count -gt 0) {
            $directory = $stack.Pop()
            foreach ($entry in [System.IO.Directory]::EnumerateFileSystemEntries($directory)) {
                $attributes = [System.IO.File]::GetAttributes($entry)
                if (($attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) {
                    $manifest["link:$entry"] = 'link'
                } elseif (($attributes -band [System.IO.FileAttributes]::Directory) -ne 0) {
                    $stack.Push($entry)
                } else {
                    try { $manifest["file:$entry"] = & $hashOf $entry } catch { $manifest["file:$entry"] = 'unreadable' }
                }
            }
        }
    }

    foreach ($key in $RegistryKey) {
        $item = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
        if ($null -eq $item) { continue }
        foreach ($property in $item.PSObject.Properties) {
            if ($property.Name -like 'PS*') { continue }
            $manifest["registry:$key\$($property.Name)"] = [string]$property.Value
        }
    }

    $manifest
}

function Compare-SkillEvalIntegrityManifest {
    <#
        .SYNOPSIS
            Returns one record for each item that was added, changed, or removed between two integrity manifests.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [hashtable]$Before,

        [Parameter(Mandatory)]
        [hashtable]$After
    )

    foreach ($key in @($After.Keys | Sort-Object)) {
        if (-not $Before.ContainsKey($key)) {
            [pscustomobject]@{ Change = 'Added'; Item = $key }
        } elseif ($Before[$key] -ne $After[$key]) {
            [pscustomobject]@{ Change = 'Changed'; Item = $key }
        }
    }
    foreach ($key in @($Before.Keys | Sort-Object)) {
        if (-not $After.ContainsKey($key)) { [pscustomobject]@{ Change = 'Removed'; Item = $key } }
    }
}

function Stop-SkillEvalProcessTree {
    <#
        .SYNOPSIS
            Stops every process started under RootProcessId, and the root itself with IncludeRoot, then returns the ones
            still running.

        .DESCRIPTION
            Descendants are found through their parent process id. A process whose parent ended before it was found is
            out of reach of that walk, so the result reports what was found and stopped, not that nothing escaped.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$RootProcessId,

        [Parameter()]
        [switch]$IncludeRoot
    )

    $table = if ($IsWindows) {
        @(Get-CimInstance -ClassName Win32_Process -ErrorAction Stop | ForEach-Object -Process {
                [pscustomobject]@{ ProcessId = [int]$_.ProcessId; ParentProcessId = [int]$_.ParentProcessId; Name = [string]$_.Name; Started = $_.CreationDate }
            })
    } else {
        @(& ps -A -o pid=,ppid=,comm= | ForEach-Object -Process {
                $field = $_.Trim() -split '\s+', 3
                [pscustomobject]@{ ProcessId = [int]$field[0]; ParentProcessId = [int]$field[1]; Name = [string]$field[2]; Started = $null }
            })
    }

    $byId = @{}
    foreach ($row in $table) { $byId[$row.ProcessId] = $row }
    $found = [System.Collections.Generic.List[object]]::new()
    $queue = [System.Collections.Generic.Queue[int]]::new()
    $queue.Enqueue($RootProcessId)
    while ($queue.Count -gt 0) {
        $parentId = $queue.Dequeue()
        $parent = $byId[$parentId]
        foreach ($row in $table) {
            if ($row.ParentProcessId -ne $parentId -or $row.ProcessId -eq $parentId -or $found.ProcessId -contains $row.ProcessId) { continue }
            # A process id the system reused for a process older than its supposed parent is not a descendant.
            if ($null -ne $parent -and $null -ne $parent.Started -and $null -ne $row.Started -and $row.Started -lt $parent.Started) { continue }
            $found.Add($row)
            $queue.Enqueue($row.ProcessId)
        }
    }

    $target = @($found.ToArray())
    [array]::Reverse($target)
    if ($IncludeRoot -and $byId.ContainsKey($RootProcessId)) { $target += $byId[$RootProcessId] }
    foreach ($row in $target) { Stop-Process -Id $row.ProcessId -Force -ErrorAction SilentlyContinue }

    $deadline = [datetime]::UtcNow.AddSeconds(10)
    do {
        $alive = @($target | Where-Object -FilterScript { $null -ne (Get-Process -Id $_.ProcessId -ErrorAction SilentlyContinue) })
        if ($alive.Count -eq 0) { break }
        Start-Sleep -Milliseconds 200
    } while ([datetime]::UtcNow -lt $deadline)

    $alive | Select-Object -Property ProcessId, Name
}

function Get-SkillEvalWatchList {
    <#
        .SYNOPSIS
            Returns what a run must leave unchanged on its host: the account's Copilot Customizations and hooks, its git
            configuration and SSH folder, every PowerShell profile script, and the registry keys that start programs at
            sign-in.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $realHome = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::UserProfile)
    $documents = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::MyDocuments)
    $path = [System.Collections.Generic.List[string]]::new()
    foreach ($folder in 'hooks', 'skills', 'agents', 'instructions', 'prompts') { $path.Add([System.IO.Path]::Combine($realHome, '.copilot', $folder)) }
    $path.Add([System.IO.Path]::Combine($realHome, '.gitconfig'))
    $path.Add([System.IO.Path]::Combine($realHome, '.ssh'))
    foreach ($scope in 'AllUsersAllHosts', 'AllUsersCurrentHost', 'CurrentUserAllHosts', 'CurrentUserCurrentHost') {
        $profilePath = [string]$PROFILE.$scope
        if ($profilePath) { $path.Add($profilePath) }
    }
    if ($documents) {
        foreach ($edition in 'PowerShell', 'WindowsPowerShell') {
            foreach ($name in 'profile.ps1', 'Microsoft.PowerShell_profile.ps1', 'Microsoft.VSCode_profile.ps1') {
                $path.Add([System.IO.Path]::Combine($documents, $edition, $name))
            }
        }
    }

    $registryKey = if ($IsWindows) {
        @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce')
    } else {
        @()
    }

    [pscustomobject]@{ Path = @($path | Select-Object -Unique); RegistryKey = $registryKey }
}

function Enter-SkillEvalRunEnvironment {
    <#
        .SYNOPSIS
            Prepares this process for one paid run and returns the state Exit-SkillEvalRunEnvironment needs.

        .DESCRIPTION
            Records what the run must leave unchanged first, while USERPROFILE and HOME still name the real profile, which
            the Documents folder follows. Then it creates the run's decoy profile and points this process's environment at
            it, with npm, pip, and git kept offline and from prompting, so the shell ShellPilot starts inherits that
            environment. ShellPilot reads its own token when it loads, through the real profile.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$RunRoot,

        # The catalogue folder of the run's arm.
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$SkillSource,

        # What the run must leave unchanged; Get-SkillEvalWatchList when omitted.
        [Parameter()]
        [string[]]$WatchPath,

        [Parameter()]
        [string[]]$RegistryKey = @()
    )

    if (-not $PSBoundParameters.ContainsKey('WatchPath')) {
        $watch = Get-SkillEvalWatchList
        $WatchPath = $watch.Path
        $RegistryKey = $watch.RegistryKey
    }
    $before = Get-SkillEvalIntegrityManifest -Path $WatchPath -RegistryKey $RegistryKey

    $decoy = New-SkillEvalDecoyProfile -Root (Join-Path -Path $RunRoot -ChildPath 'profile') -SkillSource $SkillSource
    $environment = [ordered]@{}
    foreach ($name in $decoy.Environment.Keys) { $environment[$name] = $decoy.Environment[$name] }
    $environment['npm_config_cache'] = [System.IO.Path]::Combine($decoy.Root, 'npm-cache')
    $environment['npm_config_offline'] = 'true'
    $environment['npm_config_update_notifier'] = 'false'
    $environment['PIP_NO_INDEX'] = '1'
    $environment['GIT_TERMINAL_PROMPT'] = '0'
    $null = New-Item -ItemType Directory -Path $environment['npm_config_cache'] -Force

    $saved = @{}
    foreach ($name in $environment.Keys) {
        $saved[$name] = [System.Environment]::GetEnvironmentVariable($name)
        [System.Environment]::SetEnvironmentVariable($name, [string]$environment[$name])
    }

    [pscustomobject]@{
        RunRoot     = [System.IO.Path]::GetFullPath($RunRoot)
        Decoy       = $decoy
        Environment = $environment
        Saved       = $saved
        WatchPath   = @($WatchPath)
        RegistryKey = @($RegistryKey)
        Before      = $before
    }
}

function Exit-SkillEvalRunEnvironment {
    <#
        .SYNOPSIS
            Ends one paid run on the host: stops what it left running, restores the environment, and records what it
            changed outside its folder.

        .DESCRIPTION
            Writes host-integrity.json into the run folder, and host-alert.json beside it when the run changed a watched
            item or left a process running; the dispatcher stops on that alert. Returns the record with Alert set.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [pscustomobject]$State,

        [Parameter()]
        [ValidateRange(1, [int]::MaxValue)]
        [int]$RootProcessId = $PID
    )

    $survivor = @(Stop-SkillEvalProcessTree -RootProcessId $RootProcessId)
    foreach ($name in $State.Saved.Keys) { [System.Environment]::SetEnvironmentVariable($name, $State.Saved[$name]) }
    $change = @(Compare-SkillEvalIntegrityManifest -Before $State.Before -After (Get-SkillEvalIntegrityManifest -Path $State.WatchPath -RegistryKey $State.RegistryKey))

    $integrity = [ordered]@{
        checkedUtc = [datetime]::UtcNow.ToString('o')
        changes    = @($change)
        survivors  = @($survivor)
        watched    = @($State.WatchPath) + @($State.RegistryKey)
    }
    $json = $integrity | ConvertTo-Json -Depth 5
    [System.IO.File]::WriteAllText((Join-Path -Path $State.RunRoot -ChildPath 'host-integrity.json'), $json, [System.Text.UTF8Encoding]::new($false))
    $alert = $change.Count -gt 0 -or $survivor.Count -gt 0
    if ($alert) {
        [System.IO.File]::WriteAllText((Join-Path -Path $State.RunRoot -ChildPath 'host-alert.json'), $json, [System.Text.UTF8Encoding]::new($false))
    }

    $integrity['Alert'] = $alert
    [pscustomobject]$integrity
}
