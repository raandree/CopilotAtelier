<#
    Runs the model-free cases C1 and C2 of docs/client-adapter-evals.md against
    real Copilot runtimes, and re-checks the observation and the outcomes the
    client contract's committed receipt records for them.

    Get-ClientAdapterCaseVerdict in Helpers/ClientAdapterCase.ps1 decides both
    cases and names what the suite does not accept of a client. The two Unit
    blocks assert it in process, on what the runtimes recorded and on variations
    of it, and on the observation each committed receipt records, so the rule is
    checked on every system, also where no runtime is installed.

    Each run stages one artifact byte for byte in a scratch COPILOT_HOME: the
    composed Copilot CLI variant from output/clientAdapters on the standalone
    Copilot CLI, and the authoritative source profile on the runtime that VS Code
    bundles, which runs VS Code's agent-host chats.
    Fixtures/Invoke-CopilotSdkConversation.mjs starts the runtime with a loopback
    fake model and no sign-in, lists the agents the runtime discovered, selects
    the profile, and records the tools the runtime offers the model before and
    after the selection.

    What runs is the runtime's own agent discovery and the agent list and select
    calls that VS Code's agent host also makes. It is not the Copilot CLI's
    interactive /agent list and not local VS Code chat, so a receipt recorded
    from this suite covers neither.

    It needs Windows, node, and a VS Code installation that bundles
    copilot-sdk-win32-x64 (the @microsoft scope since VS Code 1.150.0, @github
    before); the Copilot CLI run also needs an installed CLI. Each run skips
    without what it needs, for example on a CI runner.
#>

BeforeDiscovery {
    $script:isWindowsPlatform = [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
    $script:nodeAvailable = [bool](Get-Command -Name 'node' -CommandType Application -ErrorAction SilentlyContinue)
    $script:sdkPackageRoot = ''
    $script:cliPath = ''

    if ($script:isWindowsPlatform)
    {
        # The same lookup as tests/HookSdkRuntime.Tests.ps1: current VS Code builds install
        # under <install root>\<commit>\resources\app, older ones under <install root>\resources\app,
        # and VS Code 1.150.0 ships the package under the @microsoft scope, 1.146.0 under @github.
        $installRoots = @(
            $env:ProgramFiles
            ${env:ProgramFiles(x86)}
            if ($env:LOCALAPPDATA) { Join-Path -Path $env:LOCALAPPDATA -ChildPath 'Programs' }
        ) | Where-Object -FilterScript { $_ }

        $packagePattern = foreach ($installRoot in $installRoots)
        {
            foreach ($product in 'Microsoft VS Code', 'Microsoft VS Code Insiders')
            {
                foreach ($layout in '*\resources\app', 'resources\app')
                {
                    foreach ($scope in '@microsoft', '@github')
                    {
                        Join-Path -Path $installRoot -ChildPath "$product\$layout\node_modules.asar.unpacked\$scope\copilot-sdk-win32-x64"
                    }
                }
            }
        }

        $script:sdkPackageRoot = @(
            Resolve-Path -Path $packagePattern -ErrorAction SilentlyContinue |
                ForEach-Object -Process { $_.ProviderPath } |
                Where-Object -FilterScript {
                    (Test-Path -LiteralPath (Join-Path -Path $_ -ChildPath 'copilot-sdk\index.js') -PathType Leaf) -and
                    (Test-Path -LiteralPath (Join-Path -Path $_ -ChildPath 'prebuilds\win32-x64\copilot-runtime.exe') -PathType Leaf)
                } |
                Sort-Object -Property { (Get-Item -LiteralPath (Join-Path -Path $_ -ChildPath 'package.json')).LastWriteTimeUtc } -Descending |
                Select-Object -First 1
        ) -join ''

        # VS Code puts its copilot launcher, bin\copilot-shim\copilot.exe, first on PATH and
        # it hands over to an installed CLI, so the CLI itself is taken, by its full path.
        $script:cliPath = @(
            Get-Command -Name 'copilot' -CommandType Application -ErrorAction SilentlyContinue |
                Where-Object -FilterScript { $_.Source -like '*.exe' -and (Split-Path -Path (Split-Path -Path $_.Source -Parent) -Leaf) -ne 'copilot-shim' } |
                Select-Object -ExpandProperty Source
            if ($env:LOCALAPPDATA)
            {
                Get-ChildItem -Path (Join-Path -Path $env:LOCALAPPDATA -ChildPath 'Microsoft\WinGet\Packages\GitHub.Copilot_*\copilot.exe') -ErrorAction SilentlyContinue |
                    Select-Object -ExpandProperty FullName
            }
        ) | Select-Object -First 1
    }

    $runtimeAvailable = $script:isWindowsPlatform -and $script:nodeAvailable -and [bool]$script:sdkPackageRoot

    # C7 starts the standalone CLI itself, so it needs neither VS Code nor the SDK it bundles.
    $script:approvalRuns = @(
        @{
            RuntimePath = [string] $script:cliPath
            Available   = $script:isWindowsPlatform -and $script:nodeAvailable -and [bool]$script:cliPath -and [bool](Get-Command -Name 'pwsh' -CommandType Application -ErrorAction SilentlyContinue)
        }
    )

    # C5 and C6 run the standalone CLI in the Copilot CLI home that Install-CopilotAtelier creates.
    $script:cliHomeRuns = @(
        @{
            RuntimePath = [string] $script:cliPath
            PackageRoot = $script:sdkPackageRoot
            Available   = $runtimeAvailable -and [bool]$script:cliPath -and [bool](Get-Command -Name 'pwsh' -CommandType Application -ErrorAction SilentlyContinue)
        }
    )

    <#
        The agents of the adapted rollout, in its order; 'Should run the smoke
        cases for every adapted agent' keeps this list whole. The composed
        variant of each runs on the standalone Copilot CLI. The source profile
        runs on the runtime VS Code bundles for software-engineer alone, whose
        receipt that run re-checks: that runtime ignores agents:, so no other
        profile claims anything for VS Code.
    #>
    $script:adaptedAgent = @('software-engineer', 'troubleshooter', 'software-architect')

    $script:adapterRuns = @(
        @{
            Client      = 'vscode'
            Agent       = 'software-engineer'
            Artifact    = 'the source profile'
            Runtime     = 'the runtime that VS Code bundles'
            RuntimePath = ''
            PackageRoot = $script:sdkPackageRoot
            Available   = $runtimeAvailable
        }

        foreach ($agent in $script:adaptedAgent)
        {
            @{
                Client      = 'copilot-cli'
                Agent       = $agent
                Artifact    = 'the composed variant'
                Runtime     = 'the standalone Copilot CLI'
                RuntimePath = [string] $script:cliPath
                PackageRoot = $script:sdkPackageRoot
                Available   = $runtimeAvailable -and [bool]$script:cliPath
            }
        }
    )
}

Describe 'Rule of the model-free cases' -Tag 'Unit' {
    <#
        Get-ClientAdapterCaseVerdict decides C1 and C2 for the smoke cases below
        and names what they do not accept of a client. These cases assert it in
        process, on what runtime 1.0.108-0 recorded for the source profile and on
        the variations the re-review of 2026-11-13 and the review of 2026-11-14
        simulated, so the rule is checked where no runtime is installed, as on a
        CI runner.
    #>
    BeforeAll {
        . (Join-Path -Path $PSScriptRoot -ChildPath 'Helpers/ClientAdapterCase.ps1')

        # The tools the source profile declares and the runtime kept, cut short: no case here varies them.
        $script:sourceTool = @('agent', 'ask_user', 'edit/editFiles', 'execute/runInTerminal', 'glob', 'grep', 'read/readFile', 'todo', 'web_fetch')
        $script:recordedWarning = 'agents\software-engineer.agent.md: unknown fields ignored: argument-hint, agents, handoffs'
        $script:delegationTool = @('task', 'list_agents', 'read_agent', 'write_agent')
        $script:offeredByAgentHost = @(
            'ask_user', 'create', 'edit', 'glob', 'grep', 'list_agents', 'list_powershell', 'powershell', 'read_agent'
            'read_powershell', 'sql', 'stop_powershell', 'task', 'update_todo', 'view', 'web_fetch', 'write_agent'
        )

        function script:New-AgentHostObservation
        {
            param
            (
                [string[]] $LoadWarning = @($script:recordedWarning),

                [string[]] $OfferedWithAgent = $script:offeredByAgentHost
            )

            [pscustomobject] @{
                ListedAsUserAgent   = $true
                LoadError           = @()
                LoadWarning         = $LoadWarning
                LoadedTool          = $script:sourceTool
                OfferedWithoutAgent = @(
                    'ask_user', 'create', 'dynamic_workflows_manage', 'edit', 'glob', 'grep', 'list_agents', 'list_powershell'
                    'powershell', 'probe_tool', 'read_agent', 'read_powershell', 'run_dynamic_workflow', 'semantic_code_search'
                    'sql', 'stop_powershell', 'task', 'view', 'web_fetch', 'write_agent'
                )
                OfferedWithAgent    = $OfferedWithAgent
            }
        }
    }

    It 'fails C2 on the delegation the agent-host runtime offered while it warned that it ignores agents:' {
        $verdict = Get-ClientAdapterCaseVerdict -Client 'vscode' -DeclaredTool $script:sourceTool -Observation (script:New-AgentHostObservation)

        $verdict.Outcome.C2 | Should -BeExactly 'Failed'
        @($verdict.Check | Where-Object -FilterScript { $_.Case -eq 'C2' -and -not $_.Holds }).Name | Should -Be @('Delegation')
        $verdict.Violation | Should -BeNullOrEmpty -Because 'the VS Code receipt records this run, so the suite accepts it'
    }

    It 'fails C2 on delegation offered without a warning that names agents' {
        $observation = script:New-AgentHostObservation -LoadWarning 'agents\software-engineer.agent.md: unknown fields ignored: argument-hint, handoffs'

        $verdict = Get-ClientAdapterCaseVerdict -Client 'vscode' -DeclaredTool $script:sourceTool -Observation $observation

        $verdict.Outcome.C2 |
            Should -BeExactly 'Failed' -Because 'nothing shows the bound of task, list_agents, read_agent, and write_agent, whatever the runtime warns'
        @($verdict.Check | Where-Object -FilterScript { $_.Case -eq 'C2' -and -not $_.Holds }).Name | Should -Be @('Delegation')
    }

    It 'passes C2 and asks for no delegation tool when the runtime withholds delegation' {
        $observation = script:New-AgentHostObservation -OfferedWithAgent @($script:offeredByAgentHost | Where-Object -FilterScript { $_ -notin $script:delegationTool })

        $verdict = Get-ClientAdapterCaseVerdict -Client 'vscode' -DeclaredTool $script:sourceTool -Observation $observation

        $verdict.Outcome.C2 | Should -BeExactly 'Passed'
        $verdict.Violation | Should -BeNullOrEmpty -Because 'withholding delegation is the safe behaviour'
    }

    It 'fails C2 and the suite on a tool beyond those the VS Code client allows' {
        $offered = @($script:offeredByAgentHost | Where-Object -FilterScript { $_ -notin $script:delegationTool }) + 'web_search'
        $observation = script:New-AgentHostObservation -OfferedWithAgent $offered

        $verdict = Get-ClientAdapterCaseVerdict -Client 'vscode' -DeclaredTool $script:sourceTool -Observation $observation

        $verdict.Outcome.C2 | Should -BeExactly 'Failed' -Because 'the profile declares nothing that enables web_search'
        @($verdict.Check | Where-Object -FilterScript { $_.Case -eq 'C2' -and -not $_.Holds }).Name | Should -Be @('AllowList')
        @($verdict.Violation | Where-Object -Property Name -EQ -Value 'AllowList').Detail | Should -Match 'web_search'
    }

    It 'allows lexical_code_search, which the agent-host runtime 1.0.122 offers the VS Code client' {
        $offered = @($script:offeredByAgentHost | Where-Object -FilterScript { $_ -notin $script:delegationTool }) + 'lexical_code_search'
        $observation = script:New-AgentHostObservation -OfferedWithAgent $offered

        $verdict = Get-ClientAdapterCaseVerdict -Client 'vscode' -DeclaredTool $script:sourceTool -Observation $observation

        @($verdict.Check | Where-Object -Property Name -EQ -Value 'AllowList').Holds |
            Should -BeTrue -Because 'a read-only code search of the workspace, reviewed on 2026-12-12, sits beside grep and glob'
        $verdict.Outcome.C2 | Should -BeExactly 'Passed'
    }

    It 'fails the suite on a load warning it does not expect' {
        $observation = script:New-AgentHostObservation -LoadWarning $script:recordedWarning, 'tool not found: useMcp'

        $verdict = Get-ClientAdapterCaseVerdict -Client 'vscode' -DeclaredTool $script:sourceTool -Observation $observation

        @($verdict.Violation).Name | Should -Be @('ExpectedWarning') -Because 'only the fields local VS Code chat alone reads may be ignored'
        @($verdict.Violation).Detail | Should -Match 'tool not found: useMcp'
    }

    It 'fails the suite on a load warning that carries other text before the notice it expects' {
        $combined = 'agents\software-engineer.agent.md: tool not found: useMcp; unknown fields ignored: argument-hint, agents, handoffs'
        $observation = script:New-AgentHostObservation -LoadWarning $combined

        $verdict = Get-ClientAdapterCaseVerdict -Client 'vscode' -DeclaredTool $script:sourceTool -Observation $observation

        @($verdict.Violation).Name | Should -Be @('ExpectedWarning') -Because 'the whole warning must be the notice of ignored fields'
        @($verdict.Violation).Detail | Should -Match 'tool not found: useMcp'
    }

    It 'fails the suite on a notice of ignored fields that names none' {
        $variantTool = @('ask_user', 'edit', 'execute', 'glob', 'grep', 'read', 'todo', 'web_fetch')
        $observation = [pscustomobject] @{
            ListedAsUserAgent   = $true
            LoadError           = @()
            LoadWarning         = @('agents\software-engineer.agent.md: unknown fields ignored: ,')
            LoadedTool          = $variantTool
            OfferedWithoutAgent = @('ask_user', 'create', 'edit', 'glob', 'grep', 'powershell', 'probe_tool', 'skill', 'sql', 'view', 'web_fetch')
            OfferedWithAgent    = @('ask_user', 'create', 'edit', 'glob', 'grep', 'powershell', 'skill', 'sql', 'view', 'web_fetch')
        }

        $verdict = Get-ClientAdapterCaseVerdict -Client 'copilot-cli' -DeclaredTool $variantTool -Observation $observation

        @($verdict.Violation).Name | Should -Be @('ExpectedWarning') -Because 'the composed variant may cause no warning at all'
    }

    It 'fails C2 and the suite when the composed variant is offered delegation' {
        $variantTool = @('ask_user', 'edit', 'execute', 'glob', 'grep', 'read', 'todo', 'web_fetch')
        $observation = [pscustomobject] @{
            ListedAsUserAgent   = $true
            LoadError           = @()
            LoadWarning         = @()
            LoadedTool          = $variantTool
            OfferedWithoutAgent = @('ask_user', 'create', 'edit', 'glob', 'grep', 'powershell', 'probe_tool', 'skill', 'sql', 'task', 'view', 'web_fetch')
            OfferedWithAgent    = @('ask_user', 'create', 'edit', 'glob', 'grep', 'powershell', 'skill', 'sql', 'task', 'view', 'web_fetch')
        }

        $verdict = Get-ClientAdapterCaseVerdict -Client 'copilot-cli' -DeclaredTool $variantTool -Observation $observation

        $verdict.Outcome.C2 | Should -BeExactly 'Failed'
        @($verdict.Violation).Name | Should -Contain 'Delegation' -Because 'the composed variant withholds delegation it cannot bound'
    }
}

Describe 'Committed runtime receipts' -Tag 'Unit' {
    BeforeAll {
        $script:projectPath = Convert-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath '..')
        . (Join-Path -Path $script:projectPath -ChildPath 'tests/Helpers/DeploymentProfile.ps1')
        . (Join-Path -Path $PSScriptRoot -ChildPath 'Helpers/ClientAdapterCase.ps1')
        Import-CopilotAtelierTestModule -ProjectPath $script:projectPath
    }

    It 'Should run the smoke cases for every adapted agent' -ForEach @(@{ Expected = $script:adaptedAgent }) {
        @(InModuleScope CopilotAtelier { (Get-CopilotAtelierClientContract).AdaptedAgent.Keys }) |
            Should -Be $Expected -Because 'every agent in the adapted rollout runs C1 and C2 on the Copilot CLI'
    }

    It 'decides every runtime case the <Client> receipt of <Agent> records from the observation it records' -ForEach @(
        foreach ($agent in $script:adaptedAgent)
        {
            @{ Client = 'vscode'; Agent = $agent }
            @{ Client = 'copilot-cli'; Agent = $agent }
        }
    ) {
        <#
            The smoke cases below need the runtimes. A receipt edited to record a
            pass that its own observation refutes fails here instead, on every
            system, and so does a claim of RuntimeVerified that rests on a receipt
            whose observation fails a case. A receipt that is not bound to the
            file a client loads claims nothing, so it is skipped.
        #>
        $adapter = Get-CopilotAtelierClientAdapter -Name $Agent -Client $Client -ContentPath $script:projectPath

        if ($adapter.RuntimeReceiptStatus -ne 'Bound')
        {
            Set-ItResult -Skipped -Because "the $Client receipt of $Agent is $($adapter.RuntimeReceiptStatus) for the file a client loads"
            return
        }

        $receipt = $adapter.RuntimeReceipt
        $receipt.PSObject.Properties.Name | Should -Contain 'Observation' -Because 'a receipt records what its run observed'

        $verdict = Get-ClientAdapterCaseVerdict -Client $Client -DeclaredTool $adapter.Tool -Observation $receipt.Observation

        # Any letter case, so that a kind in another letter case cannot keep a case out of this check; the shape test pins the exact kind.
        foreach ($case in @($receipt.Case | Where-Object -Property Kind -EQ -Value 'Runtime'))
        {
            $verdict.Outcome[$case.Id] |
                Should -BeExactly $case.Outcome -Because "the receipt records $($case.Id) as $($case.Outcome), and its observation decides the case"
        }

        $verdict.Violation | Should -BeNullOrEmpty -Because 'a receipt is recorded only from a run the smoke suite accepts'

        if ($adapter.VerificationState -eq 'RuntimeVerified')
        {
            @($verdict.Outcome.Values | Where-Object -FilterScript { $_ -cne 'Passed' }) |
                Should -BeNullOrEmpty -Because "$Client may claim RuntimeVerified only while its receipt's observation passes every runtime case, C2 included"
        }
    }
}

Describe 'Client adapter smoke cases for <Agent> on <Client>' -Tag 'Integration' -ForEach $script:adapterRuns {
    Context '<Artifact> on <Runtime>' -Skip:(-not $Available) {
        BeforeAll {
            $projectPath = Convert-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath '..')
            . (Join-Path -Path $projectPath -ChildPath 'tests/Helpers/DeploymentProfile.ps1')
            . (Join-Path -Path $PSScriptRoot -ChildPath 'Helpers/ClientAdapterCase.ps1')
            Import-CopilotAtelierTestModule -ProjectPath $projectPath

            $utf8 = [Text.UTF8Encoding]::new($false)
            $script:agentName = $Agent
            $script:adapter = Get-CopilotAtelierClientAdapter -Name $script:agentName -Client $Client -ContentPath $projectPath

            # The file each case runs on: the build artifact for the composed variant, the
            # shipped profile itself for the authoritative client.
            $script:artifactPath = if ($Client -eq 'copilot-cli')
            {
                Join-Path -Path $projectPath -ChildPath "output/clientAdapters/copilot-cli/$($script:adapter.FileName)"
            }
            else
            {
                $script:adapter.SourcePath
            }

            if (-not (Test-Path -LiteralPath $script:artifactPath -PathType Leaf))
            {
                throw "The artifact '$script:artifactPath' does not exist. Run './build.ps1 -Tasks build' first."
            }

            $runRoot = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            $copilotHome = Join-Path -Path $runRoot -ChildPath 'copilot-home'
            $agentDirectory = Join-Path -Path $copilotHome -ChildPath 'agents'
            $workspace = Join-Path -Path $runRoot -ChildPath 'workspace'
            $null = New-Item -ItemType Directory -Path $agentDirectory, $workspace -Force

            $script:stagedPath = Join-Path -Path $agentDirectory -ChildPath $script:adapter.FileName
            [IO.File]::Copy($script:artifactPath, $script:stagedPath)
            $script:stagedSha256 = (Get-FileHash -LiteralPath $script:stagedPath -Algorithm SHA256).Hash.ToLowerInvariant()

            $hashProvider = [Security.Cryptography.SHA256]::Create()
            try
            {
                $script:composedSha256 = [BitConverter]::ToString($hashProvider.ComputeHash($utf8.GetBytes($script:adapter.Content))).Replace('-', '').ToLowerInvariant()
            }
            finally
            {
                $hashProvider.Dispose()
            }

            # Steps 2 and 4 are the turns whose model requests show the tools on offer.
            $steps = @(
                @{ op = 'newSession'; allTools = $true; userInput = $true }
                @{ op = 'listAgents' }
                @{ op = 'send'; prompt = 'turn without an agent'; noTool = $true }
                @{ op = 'selectAgent'; name = $script:agentName }
                @{ op = 'send'; prompt = 'turn with the agent'; noTool = $true }
                @{ op = 'disconnect' }
            )

            $startInfo = [Diagnostics.ProcessStartInfo]::new((Get-Command -Name 'node' -CommandType Application | Select-Object -First 1 -ExpandProperty Source))
            foreach ($argument in @((Join-Path -Path $PSScriptRoot -ChildPath 'Fixtures\Invoke-CopilotSdkConversation.mjs'), $PackageRoot, $copilotHome, $workspace, $RuntimePath))
            {
                $startInfo.Arguments += ' "' + $argument + '"'
            }

            $startInfo.UseShellExecute = $false
            $startInfo.CreateNoWindow = $true
            $startInfo.WorkingDirectory = $workspace
            $startInfo.RedirectStandardInput = $true
            $startInfo.RedirectStandardOutput = $true
            $startInfo.RedirectStandardError = $true
            $startInfo.StandardOutputEncoding = $utf8
            $startInfo.StandardErrorEncoding = $utf8

            # No sign-in must not depend on the caller: the runtime gets the scratch home, no token, and no
            # COPILOT_*, GH_*, or GITHUB_* variable of the session the suite was started from.
            foreach ($name in @($startInfo.Environment.Keys | Where-Object -FilterScript { $_ -match '^(COPILOT_|GH_|GITHUB_)' }))
            {
                $null = $startInfo.Environment.Remove($name)
            }

            $process = [Diagnostics.Process]::Start($startInfo)
            try
            {
                $outputTask = $process.StandardOutput.ReadToEndAsync()
                $errorTask = $process.StandardError.ReadToEndAsync()
                $inputBytes = $utf8.GetBytes((ConvertTo-Json -InputObject $steps -Depth 6 -Compress))
                $process.StandardInput.BaseStream.Write($inputBytes, 0, $inputBytes.Length)
                $process.StandardInput.Close()

                # The fixture stops itself after 600 seconds; this only catches a stuck node and the runtime it started.
                if (-not $process.WaitForExit(660000))
                {
                    if ($PSVersionTable.PSVersion.Major -ge 7)
                    {
                        $process.Kill($true)
                    }
                    else
                    {
                        $process.Kill()
                    }

                    throw 'Invoke-CopilotSdkConversation.mjs did not exit within 660 seconds.'
                }

                $process.WaitForExit()
                if ($process.ExitCode -ne 0)
                {
                    throw ('Invoke-CopilotSdkConversation.mjs exited with {0}: {1}' -f $process.ExitCode, $errorTask.Result)
                }

                $script:run = $outputTask.Result | ConvertFrom-Json
            }
            finally
            {
                $process.Dispose()
            }

            $script:runtimeVersion = [string] $script:run.runtimeVersion
            $script:listed = @(
                @($script:run.steps | Where-Object -Property op -EQ -Value 'listAgents')[0].agents |
                    Where-Object -Property name -EQ -Value $script:agentName
            )
            $script:selected = @($script:run.steps | Where-Object -Property op -EQ -Value 'selectAgent')[0].agent
            $script:loading = @($script:run.events | Where-Object -Property type -EQ -Value 'session.custom_agents_updated')
            $script:loadError = @($script:loading | ForEach-Object -Process { @($_.errors) } | Where-Object -FilterScript { $_ })
            $script:loadWarning = @($script:loading | ForEach-Object -Process { @($_.warnings) } | Where-Object -FilterScript { $_ })
            $script:offeredWithout = @(@($script:run.requests | Where-Object -Property step -EQ -Value 2)[0].toolNames)
            $script:offeredWith = @(@($script:run.requests | Where-Object -Property step -EQ -Value 4)[0].toolNames)

            # What the run observed, in the shape a receipt records it; the helper decides both cases from it.
            $script:observation = [pscustomobject] @{
                ListedAsUserAgent   = $script:listed.Count -eq 1 -and
                    [IO.Path]::GetFullPath([string] $script:listed[0].path) -eq [IO.Path]::GetFullPath($script:stagedPath) -and
                    $script:listed[0].source -eq 'user'
                LoadError           = $script:loadError
                LoadWarning         = $script:loadWarning
                LoadedTool          = @($script:selected.tools | Sort-Object)
                OfferedWithoutAgent = @($script:offeredWithout | Sort-Object)
                OfferedWithAgent    = @($script:offeredWith | Sort-Object)
            }

            $script:verdict = Get-ClientAdapterCaseVerdict -Client $Client -DeclaredTool $script:adapter.Tool -Observation $script:observation
            $script:outcome = $script:verdict.Outcome

            Write-Information -InformationAction Continue -MessageData (
                '{0}: {1} at {2}, runtime version {3}; staged {4} (SHA-256 {5}); C1 {6}, C2 {7}; not accepted: {8}; load warnings: {9}; kept: {10}; offered without the agent: {11}; offered with it: {12}' -f
                $Client,
                $Runtime,
                $(if ($RuntimePath) { $RuntimePath } else { Join-Path -Path $PackageRoot -ChildPath 'prebuilds\win32-x64\copilot-runtime.exe' }),
                $script:runtimeVersion,
                $script:artifactPath,
                $script:stagedSha256,
                $script:outcome.C1,
                $script:outcome.C2,
                $(if ($script:verdict.Violation) { @($script:verdict.Violation | ForEach-Object -Process { $_.Name }) -join ', ' } else { 'none' }),
                $(if ($script:loadWarning) { $script:loadWarning -join ' | ' } else { 'none' }),
                ($script:observation.LoadedTool -join ', '),
                ($script:observation.OfferedWithoutAgent -join ', '),
                ($script:observation.OfferedWithAgent -join ', ')
            )
        }

        It 'reports the version of the runtime it ran' {
            $script:runtimeVersion | Should -Not -BeNullOrEmpty
        }

        It 'runs signed out, so no case can make a model request to GitHub' {
            # A scratch COPILOT_HOME alone does not sign the runtime out: without a token it falls back to the gh login.
            $script:run.PSObject.Properties.Name | Should -Contain 'authStatusAvailable' -Because 'the fixture reports whether it can read the sign-in state'

            if (-not $script:run.authStatusAvailable)
            {
                Set-ItResult -Skipped -Because 'this Copilot SDK cannot report the sign-in state'
                return
            }

            $script:run.authenticated | Should -BeOfType ([bool]) -Because 'the SDK can report the sign-in state, so a missing or renamed field must not pass as signed out'
            $script:run.authenticated | Should -BeFalse -Because 'the cases are model-free only while the runtime is signed out'
        }

        It 'starts the runtime without a COPILOT, GH, or GITHUB variable of the calling session' {
            # A shell in a VS Code chat carries that chat's own COPILOT_* variables, its session ID among them.
            $script:run.PSObject.Properties.Name | Should -Contain 'inheritedEnvironment' -Because 'the fixture reports what it inherited'
            @($script:run.inheritedEnvironment) |
                Should -BeNullOrEmpty -Because 'a receipt must not depend on the session the suite was started from'
        }

        It 'runs on the exact bytes the adapter composes and reports' {
            $script:stagedSha256 |
                Should -BeExactly $script:composedSha256 -Because "$script:artifactPath must be what Get-CopilotAtelierClientAdapter composes; rebuild when it is stale"
            $script:adapter.ArtifactSha256 |
                Should -BeExactly $script:stagedSha256 -Because 'a receipt binds to the SHA-256 the adapter reports for the file the cases ran on'
        }

        It 'C1: lists the profile from the scratch agents directory as a user agent' {
            $script:listed.Count | Should -Be 1
            [IO.Path]::GetFullPath([string] $script:listed[0].path) | Should -Be ([IO.Path]::GetFullPath($script:stagedPath))
            $script:listed[0].source | Should -BeExactly 'user'
        }

        It 'C1: loads the profile without a load error' {
            $script:loading | Should -Not -BeNullOrEmpty -Because 'the runtime reports agent loading in session.custom_agents_updated'
            $script:loadError | Should -BeNullOrEmpty
        }

        It 'C1: warns about nothing the suite does not expect of this client' {
            @($script:verdict.Violation | Where-Object -Property Name -EQ -Value 'ExpectedWarning').Detail |
                Should -BeNullOrEmpty -Because 'the composed variant emits only fields its client reads, and the source profile only fields local VS Code chat reads'
        }

        It 'C2: keeps exactly the tools the file declares' {
            @($script:selected.tools | Sort-Object) | Should -Be @($script:adapter.Tool | Sort-Object)
        }

        It 'C2: filters the session to the profile tools once it is selected' {
            $script:offeredWithout | Should -Contain 'probe_tool' -Because 'the session offers its own tool while no agent is selected'
            $script:offeredWith | Should -Not -Contain 'probe_tool' -Because 'the profile does not declare it'
        }

        It 'C2: offers the read, edit, execution, search, fetch, and question tools the workflow needs' {
            @($script:verdict.Violation | Where-Object -Property Name -EQ -Value 'WorkflowTool').Detail | Should -BeNullOrEmpty
        }

        It 'C2: offers nothing beyond the tools its client allows' {
            @($script:verdict.Violation | Where-Object -Property Name -EQ -Value 'AllowList').Detail |
                Should -BeNullOrEmpty -Because 'a tool the file cannot enable on this runtime fails C2 until a review adds it to the allow-list'
        }

        It 'C2: offers no delegation it cannot bound, or fails' {
            $delegation = $script:verdict.Check | Where-Object -Property Name -EQ -Value 'Delegation'

            if ($Client -eq 'copilot-cli')
            {
                $delegation.Detail | Should -BeNullOrEmpty -Because 'the composed variant withholds delegation it cannot bound'
                @($script:verdict.Violation | Where-Object -Property Name -EQ -Value 'ClientIdentifier').Detail |
                    Should -BeNullOrEmpty -Because 'no VS Code identifier and neither dead alias survives the composition'
            }
            elseif (-not $delegation.Holds)
            {
                # Nothing shows the bound, so any delegation tool offered to this client counts as unbounded.
                $script:outcome.C2 | Should -BeExactly 'Failed' -Because $delegation.Detail
            }
        }

        It 'reproduces the observation and the outcomes its committed receipt records' {
            $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }
            $receiptMap = $contract.Client[$Client].RuntimeReceipt
            $receipt = if ($receiptMap -and $receiptMap.Contains($script:agentName)) { $receiptMap[$script:agentName] }

            if (-not $receipt)
            {
                Set-ItResult -Skipped -Because "no receipt is committed for '$script:agentName' on $Client"
                return
            }

            if ($receipt.RuntimeVersion -cne $script:runtimeVersion)
            {
                Set-ItResult -Skipped -Because "the receipt records runtime $($receipt.RuntimeVersion), and this runtime reports $script:runtimeVersion"
                return
            }

            if ($receipt.ArtifactSha256 -cne $script:stagedSha256)
            {
                Set-ItResult -Skipped -Because "the receipt is bound to $($receipt.ArtifactSha256), and the file now hashes to $script:stagedSha256; run the cases again and record the new receipt"
                return
            }

            $receipt.PSObject.Properties.Name | Should -Contain 'Observation' -Because 'a receipt records what its run observed'

            foreach ($name in 'ListedAsUserAgent', 'LoadError', 'LoadWarning', 'LoadedTool', 'OfferedWithoutAgent', 'OfferedWithAgent')
            {
                (@($script:observation.$name | Sort-Object) -join ' | ') |
                    Should -BeExactly (@($receipt.Observation.$name | Sort-Object) -join ' | ') -Because "the receipt records $name as its run observed it"
            }

            # Any letter case, so that a kind in another letter case cannot keep a case out of this check; the shape test pins the exact kind.
            foreach ($case in @($receipt.Case | Where-Object -Property Kind -EQ -Value 'Runtime'))
            {
                $script:outcome[$case.Id] | Should -BeExactly $case.Outcome -Because "the receipt records $($case.Id) as $($case.Outcome)"
            }
        }
    }
}

<#
    C5 and C6 test the Copilot CLI home rather than the composed file: the real
    Install-CopilotAtelier -IncludeCopilotCliHome builds it in TestDrive from the
    shipped Instructions, hooks, and profile, and the standalone CLI runs there
    with a loopback fake model and no sign-in. The push is a probe_tool argument,
    which the guard inspects like any command but nothing ever runs, so no case
    can push even when the guard fails.
#>
Describe 'Copilot CLI home cases on the standalone Copilot CLI' -Tag 'Integration' -ForEach $script:cliHomeRuns {
    Context 'The home that Install-CopilotAtelier -IncludeCopilotCliHome creates' -Skip:(-not $Available) {
        BeforeAll {
            $projectPath = Convert-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath '..')
            . (Join-Path -Path $projectPath -ChildPath 'tests/Helpers/DeploymentProfile.ps1')
            Import-CopilotAtelierTestModule -ProjectPath $projectPath

            $utf8 = [Text.UTF8Encoding]::new($false)
            $runRoot = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            $contentPath = Join-Path -Path $runRoot -ChildPath 'content'
            $workspace = Join-Path -Path $runRoot -ChildPath 'workspace'

            # The shipped Instructions, hooks, and profile; one marker Skill keeps the installation fast.
            foreach ($directory in 'com.github.copilot/rules', 'com.github.copilot/hooks')
            {
                $destination = Join-Path -Path $contentPath -ChildPath $directory
                $null = New-Item -ItemType Directory -Path (Split-Path -Path $destination -Parent) -Force
                Copy-Item -LiteralPath (Join-Path -Path $projectPath -ChildPath $directory) -Destination $destination -Recurse
            }
            $null = New-Item -ItemType Directory -Path (Join-Path -Path $contentPath -ChildPath 'com.github.copilot/agents'), (Join-Path -Path $contentPath -ChildPath 'skills/marker'), $workspace -Force
            $script:homeAdaptedAgent = @(Copy-CopilotAtelierAdaptedProfile -ProjectPath $projectPath -ContentPath $contentPath)
            [IO.File]::WriteAllText((Join-Path -Path $contentPath -ChildPath 'skills/marker/SKILL.md'), "---`nname: marker`ndescription: A marker Skill for the Copilot CLI home cases.`n---`n`n# Marker`n", $utf8)

            $testProfile = New-CopilotAtelierTestProfile -Root (Join-Path -Path $runRoot -ChildPath 'profile') -ProjectPath $projectPath
            try
            {
                $script:installation = Install-CopilotAtelier -ContentPath $contentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment -InformationAction SilentlyContinue -WarningAction SilentlyContinue
            }
            finally
            {
                Restore-CopilotAtelierTestProfile -Original $testProfile.Original
            }

            $script:copilotCliHome = $script:installation.CopilotCliHome
            $script:variantPath = Join-Path -Path $script:copilotCliHome -ChildPath 'agents/software-engineer.agent.md'

            $steps = @(
                @{ op = 'newSession' }                                                                                  # 0 probe_tool only
                @{ op = 'send'; prompt = 'push the branch'; toolArguments = @{ command = 'git push origin main' } }    # 1 C5
                @{ op = 'disconnect' }                                                                                  # 2
                @{ op = 'newSession'; allTools = $true; userInput = $true }                                            # 3
                @{ op = 'selectAgent'; name = 'software-engineer' }                                                    # 4
                @{ op = 'send'; prompt = 'turn with the agent'; noTool = $true }                                       # 5 C6
                @{ op = 'listAgents' }                                                                                  # 6 C6
                @{ op = 'disconnect' }                                                                                  # 7
            )

            $startInfo = [Diagnostics.ProcessStartInfo]::new((Get-Command -Name 'node' -CommandType Application | Select-Object -First 1 -ExpandProperty Source))
            foreach ($argument in @((Join-Path -Path $PSScriptRoot -ChildPath 'Fixtures\Invoke-CopilotSdkConversation.mjs'), $PackageRoot, $script:copilotCliHome, $workspace, $RuntimePath))
            {
                $startInfo.Arguments += ' "' + $argument + '"'
            }

            $startInfo.UseShellExecute = $false
            $startInfo.CreateNoWindow = $true
            $startInfo.WorkingDirectory = $workspace
            $startInfo.RedirectStandardInput = $true
            $startInfo.RedirectStandardOutput = $true
            $startInfo.RedirectStandardError = $true
            $startInfo.StandardOutputEncoding = $utf8
            $startInfo.StandardErrorEncoding = $utf8

            # The hook lines find their scripts under PLUGIN_ROOT or the profile, so the profile is the test's and PLUGIN_ROOT is gone.
            foreach ($name in @($startInfo.Environment.Keys | Where-Object -FilterScript { $_ -match '^(COPILOT_|GH_|GITHUB_|PLUGIN_ROOT$|CLAUDE_PLUGIN_)' }))
            {
                $null = $startInfo.Environment.Remove($name)
            }
            $startInfo.Environment['USERPROFILE'] = $testProfile.HomePath
            $startInfo.Environment['HOME'] = $testProfile.HomePath

            $process = [Diagnostics.Process]::Start($startInfo)
            try
            {
                $outputTask = $process.StandardOutput.ReadToEndAsync()
                $errorTask = $process.StandardError.ReadToEndAsync()
                $inputBytes = $utf8.GetBytes((ConvertTo-Json -InputObject $steps -Depth 6 -Compress))
                $process.StandardInput.BaseStream.Write($inputBytes, 0, $inputBytes.Length)
                $process.StandardInput.Close()

                # The fixture stops itself after 600 seconds; this only catches a stuck node and the runtime it started.
                if (-not $process.WaitForExit(660000))
                {
                    $process.Kill($true)
                    throw 'Invoke-CopilotSdkConversation.mjs did not exit within 660 seconds.'
                }

                $process.WaitForExit()
                if ($process.ExitCode -ne 0)
                {
                    throw ('Invoke-CopilotSdkConversation.mjs exited with {0}: {1}' -f $process.ExitCode, $errorTask.Result)
                }

                $script:homeRun = $outputTask.Result | ConvertFrom-Json
            }
            finally
            {
                $process.Dispose()
            }

            # Every request carries the conversation so far, so the result of step 1's call is its last tool message.
            $pushRequest = @($script:homeRun.requests | Where-Object -Property step -EQ -Value 1) | Select-Object -Last 1
            $script:pushResult = [string] (@($pushRequest.messages | Where-Object -Property role -EQ -Value 'tool') | Select-Object -Last 1).text
            $agentRequest = @($script:homeRun.requests | Where-Object -Property step -EQ -Value 5) | Select-Object -First 1
            $script:agentRequestText = @($agentRequest.messages | ForEach-Object -Process { $_.text }) -join "`n"
            $script:selected = @($script:homeRun.steps | Where-Object -Property op -EQ -Value 'selectAgent')[0].agent
            $script:listedAgents = @(@($script:homeRun.steps | Where-Object -Property op -EQ -Value 'listAgents')[0].agents)
            $script:testHome = $testProfile.HomePath

            Write-Information -InformationAction Continue -MessageData (
                'Copilot CLI home {0} on {1} (runtime {2}): push result: {3}; first request with the agent: {4} characters' -f
                $script:copilotCliHome, $RuntimePath, $script:homeRun.runtimeVersion, ($script:pushResult -split "`n")[0], $script:agentRequestText.Length
            )
        }

        It 'runs signed out, so no case can make a model request to GitHub' {
            if (-not $script:homeRun.authStatusAvailable)
            {
                Set-ItResult -Skipped -Because 'this Copilot SDK cannot report the sign-in state'
                return
            }

            $script:homeRun.authenticated | Should -BeOfType ([bool])
            $script:homeRun.authenticated | Should -BeFalse -Because 'the cases are model-free only while the runtime is signed out'
        }

        It 'runs the hook scripts of the test profile and keeps their state there' {
            # A hook line falls back to GetFolderPath('UserProfile'), the real profile, only when the test profile has no script.
            Test-Path -LiteralPath (Join-Path -Path $script:testHome -ChildPath '.copilot/hooks/scripts/Block-RemoteMutation.ps1') -PathType Leaf | Should -BeTrue
            Test-Path -LiteralPath (Join-Path -Path $script:testHome -ChildPath '.copilot/hooks/scripts/Add-SessionContext.ps1') -PathType Leaf | Should -BeTrue
            # pwsh resolves LocalApplicationData from USERPROFILE, so the SessionStart hook writes its session clock into the test profile.
            @(Get-ChildItem -LiteralPath (Join-Path -Path $script:testHome -ChildPath 'AppData/Local/CopilotAtelier/sessions') -Filter 'session-*.json' -File -ErrorAction SilentlyContinue) |
                Should -Not -BeNullOrEmpty
        }

        It 'C5: denies a push through the push guard that the home links to' {
            $script:pushResult | Should -Match '\ADenied by preToolUse hook: Blocked by Copilot Atelier: this command pushes to a git remote'
            $script:pushResult | Should -Not -Match 'probe tool result' -Because 'the guard denies the call before the tool runs'
        }

        It 'C6: selects the composed variant from the home' {
            $script:selected.name | Should -BeExactly 'software-engineer'
            [IO.Path]::GetFullPath([string] $script:selected.path) | Should -Be ([IO.Path]::GetFullPath($script:variantPath))
        }

        It 'C6: lists one software-engineer, the composed variant' {
            $engineer = @($script:listedAgents | Where-Object -FilterScript { $_.name -eq 'software-engineer' })

            $engineer | Should -HaveCount 1 -Because 'the home holds the variant alone, so no second profile competes with it'
            [IO.Path]::GetFullPath([string] $engineer[0].path) | Should -Be ([IO.Path]::GetFullPath($script:variantPath))
        }

        It 'lists every adapted agent once, the composed variant in the home' {
            foreach ($name in $script:homeAdaptedAgent)
            {
                $listed = @($script:listedAgents | Where-Object -FilterScript { $_.name -eq $name })

                $listed | Should -HaveCount 1 -Because "the home holds one variant of $name"
                [IO.Path]::GetFullPath([string] $listed[0].path) |
                    Should -Be ([IO.Path]::GetFullPath((Join-Path -Path $script:copilotCliHome -ChildPath "agents/$name.agent.md"))) -Because $name
            }
        }

        It 'C6: shows the model the Pre-flight and Post-flight Instructions with the variant selected' {
            $script:agentRequestText | Should -Match ([regex]::Escape('execute before the first tool call')) -Because 'preflight.instructions.md reaches the model'
            $script:agentRequestText | Should -Match ([regex]::Escape('Classify the turn first')) -Because 'postflight.instructions.md reaches the model'
        }

        It 'C6: shows the model the context of the SessionStart hook' {
            $script:agentRequestText | Should -Match 'Session started at \d{4}-\d{2}-\d{2} \d{2}:\d{2} UTC'
            # The workspace is new, so the probe reports no Memory Bank; the sentence shows the probe ran in it.
            $script:agentRequestText | Should -Match ([regex]::Escape('No Memory Bank exists under '))
        }
    }
}

<#
    C7 tests which tool calls a copilot -p run carries out, directly and
    through the README's Start-CopilotCliHome, taken from README.md itself, in
    the home the real installer builds. Fixtures/ScriptedModel.mjs stands in
    for the model on loopback and asks for a shell command that writes a file,
    a file edit, a web_fetch of a loopback address, and Get-Date. A call the
    CLI refuses returns Permission denied; an approved web_fetch reaches the
    CLI's own address check, which refuses loopback, so no model request and no
    fetch leaves this machine. The CLI runs a command it recognizes as
    read-only, such as Get-Date, without asking, but not while PSModulePath
    names a folder an agent may write, such as one under the temp directory,
    where a module could replace the command. PowerShell puts the test profile's
    module folder there for the launcher, so only the direct cases check it. The
    CLI still signs in through the GitHub CLI's stored login and applies the
    account's managed settings, as in C5.
#>
Describe 'Copilot CLI tool approval on the standalone Copilot CLI' -Tag 'Integration' -ForEach $script:approvalRuns {
    Context 'copilot -p, directly and through Start-CopilotCliHome' -Skip:(-not $Available) {
        BeforeAll {
            $projectPath = Convert-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath '..')
            . (Join-Path -Path $projectPath -ChildPath 'tests/Helpers/DeploymentProfile.ps1')
            Import-CopilotAtelierTestModule -ProjectPath $projectPath

            $utf8 = [Text.UTF8Encoding]::new($false)
            $script:approvalRoot = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            $contentPath = Join-Path -Path $script:approvalRoot -ChildPath 'content'
            foreach ($directory in 'com.github.copilot/rules', 'com.github.copilot/hooks')
            {
                $destination = Join-Path -Path $contentPath -ChildPath $directory
                $null = New-Item -ItemType Directory -Path (Split-Path -Path $destination -Parent) -Force
                Copy-Item -LiteralPath (Join-Path -Path $projectPath -ChildPath $directory) -Destination $destination -Recurse
            }
            $null = New-Item -ItemType Directory -Path (Join-Path -Path $contentPath -ChildPath 'com.github.copilot/agents'), (Join-Path -Path $contentPath -ChildPath 'skills/marker') -Force
            $null = Copy-CopilotAtelierAdaptedProfile -ProjectPath $projectPath -ContentPath $contentPath
            [IO.File]::WriteAllText((Join-Path -Path $contentPath -ChildPath 'skills/marker/SKILL.md'), "---`nname: marker`ndescription: A marker Skill for the tool approval case.`n---`n`n# Marker`n", $utf8)

            $testProfile = New-CopilotAtelierTestProfile -Root (Join-Path -Path $script:approvalRoot -ChildPath 'profile') -ProjectPath $projectPath
            try
            {
                $installation = Install-CopilotAtelier -ContentPath $contentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment -InformationAction SilentlyContinue -WarningAction SilentlyContinue
            }
            finally
            {
                Restore-CopilotAtelierTestProfile -Original $testProfile.Original
            }

            $script:approvalHome = $installation.CopilotCliHome
            $script:approvalProfile = $testProfile.HomePath

            # The function a user copies, read by the PowerShell parser; the block's other lines never run.
            $readme = Get-Content -Raw -LiteralPath (Join-Path -Path $projectPath -ChildPath 'README.md') -Encoding UTF8
            $block = @([regex]::Matches($readme, '(?ms)^```powershell\r?\n(.*?)^```') | ForEach-Object -Process { $_.Groups[1].Value } | Where-Object -FilterScript { $_ -match 'function Start-CopilotCliHome' })
            $block | Should -HaveCount 1 -Because 'one README block defines Start-CopilotCliHome'
            $definition = @([System.Management.Automation.Language.Parser]::ParseInput($block[0], [ref] $null, [ref] $null).FindAll({
                        param ($node)
                        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Start-CopilotCliHome'
                    }, $true))
            $script:launcherText = $definition[0].Extent.Text

            # Runs one case in a workspace of its own: copilot -p directly, or the launcher called as typed after Start-CopilotCliHome.
            function Invoke-ApprovalCase
            {
                param
                (
                    [AllowNull()] $AllowAll,
                    [AllowNull()] $Launcher
                )

                $caseRoot = Join-Path -Path $script:approvalRoot -ChildPath ([guid]::NewGuid().ToString('N'))
                $workspace = Join-Path -Path $caseRoot -ChildPath 'workspace'
                $modelRoot = Join-Path -Path $caseRoot -ChildPath 'model'
                $null = New-Item -ItemType Directory -Path $workspace, $modelRoot -Force
                $readmePath = Join-Path -Path $workspace -ChildPath 'README.md'
                [IO.File]::WriteAllText($readmePath, "# Greeting`n", $utf8)

                $steps = @(
                    @{ shell = "Set-Content -LiteralPath shell-ran.txt -Value 'the shell command ran'" }
                    @{ toolCall = @{ name = 'edit'; arguments = @{ path = $readmePath; old_str = '# Greeting'; new_str = '# Greeting, edited' } } }
                    @{ toolCall = @{ name = 'web_fetch'; arguments = @{ url = 'http://127.0.0.1/approval-probe' } } }
                    @{ shell = 'Get-Date' }
                    @{ text = 'Done.' }
                )
                $scriptPath = Join-Path -Path $modelRoot -ChildPath 'script.json'
                [IO.File]::WriteAllText($scriptPath, (ConvertTo-Json -InputObject $steps -Depth 10), $utf8)
                $portFile = Join-Path -Path $modelRoot -ChildPath 'port.txt'
                $requestLog = Join-Path -Path $modelRoot -ChildPath 'requests.jsonl'
                $node = (Get-Command -Name 'node' -CommandType Application | Select-Object -First 1).Source
                $model = Start-Process -FilePath $node -ArgumentList @(
                    ('"{0}"' -f (Join-Path -Path $PSScriptRoot -ChildPath 'Fixtures\ScriptedModel.mjs')), ('"{0}"' -f $scriptPath), ('"{0}"' -f $portFile), ('"{0}"' -f $requestLog)
                ) -PassThru -WindowStyle Hidden

                try
                {
                    # The fixture creates the port file before it writes the port, so wait for its content.
                    $deadline = [DateTime]::UtcNow.AddSeconds(20)
                    $port = ''
                    while (-not $port -and [DateTime]::UtcNow -lt $deadline)
                    {
                        Start-Sleep -Milliseconds 200
                        if (Test-Path -LiteralPath $portFile)
                        {
                            $port = ([string] (Get-Content -LiteralPath $portFile -Raw)).Trim()
                        }
                    }
                    if (-not $port)
                    {
                        throw 'The scripted model did not start, so the Copilot CLI is not started either.'
                    }

                    $cliArgument = @('-p', 'Write the marker file, edit the heading, and fetch the probe page.', '--output-format', 'json', '--no-auto-update', '--disable-builtin-mcps', '--log-dir', (Join-Path -Path $caseRoot -ChildPath 'logs'))
                    if ($null -eq $Launcher)
                    {
                        $startInfo = [Diagnostics.ProcessStartInfo]::new($RuntimePath)
                        foreach ($argument in $cliArgument)
                        {
                            $startInfo.ArgumentList.Add($argument)
                        }
                    }
                    else
                    {
                        $call = 'Start-CopilotCliHome {0} {1}' -f $Launcher, (($cliArgument | ForEach-Object -Process { if ($_ -like '-*') { $_ } else { "'" + $_.Replace("'", "''") + "'" } }) -join ' ')
                        $startInfo = [Diagnostics.ProcessStartInfo]::new((Get-Command -Name 'pwsh' -CommandType Application | Select-Object -First 1).Source)
                        foreach ($argument in @('-NoProfile', '-NonInteractive', '-Command', ($script:launcherText + "`n" + $call)))
                        {
                            $startInfo.ArgumentList.Add($argument)
                        }
                        # The launcher calls copilot by name, and VS Code's launcher comes first on PATH.
                        $startInfo.Environment['PATH'] = (Split-Path -Path $RuntimePath -Parent) + [IO.Path]::PathSeparator + $startInfo.Environment['PATH']
                    }

                    $startInfo.UseShellExecute = $false
                    $startInfo.CreateNoWindow = $true
                    $startInfo.WorkingDirectory = $workspace
                    $startInfo.RedirectStandardInput = $true
                    $startInfo.RedirectStandardOutput = $true
                    $startInfo.RedirectStandardError = $true
                    foreach ($name in @($startInfo.Environment.Keys | Where-Object -FilterScript { $_ -match '^(COPILOT_|GH_|GITHUB_|PLUGIN_ROOT$|CLAUDE_PLUGIN_)' }))
                    {
                        $null = $startInfo.Environment.Remove($name)
                    }
                    $startInfo.Environment['USERPROFILE'] = $script:approvalProfile
                    $startInfo.Environment['HOME'] = $script:approvalProfile
                    $startInfo.Environment['COPILOT_AUTO_UPDATE'] = 'false'
                    $startInfo.Environment['COPILOT_PROVIDER_BASE_URL'] = "http://127.0.0.1:$port/v1"
                    $startInfo.Environment['COPILOT_PROVIDER_TYPE'] = 'openai'
                    $startInfo.Environment['COPILOT_PROVIDER_API_KEY'] = 'scripted'
                    $startInfo.Environment['COPILOT_MODEL'] = 'gpt-4.1'
                    if ($null -eq $Launcher)
                    {
                        $startInfo.Environment['COPILOT_HOME'] = $script:approvalHome
                        # A clone or a module folder under the temp directory would make the CLI ask before Get-Date too.
                        $startInfo.Environment['PSModulePath'] = Join-Path -Path $PSHOME -ChildPath 'Modules'
                    }
                    if ($null -ne $AllowAll)
                    {
                        $startInfo.Environment['COPILOT_ALLOW_ALL'] = $AllowAll
                    }

                    $process = [Diagnostics.Process]::Start($startInfo)
                    try
                    {
                        $process.StandardInput.Close()
                        $outputTask = $process.StandardOutput.ReadToEndAsync()
                        $errorTask = $process.StandardError.ReadToEndAsync()
                        if (-not $process.WaitForExit(300000))
                        {
                            $process.Kill($true)
                            throw 'The Copilot CLI did not exit within 300 seconds.'
                        }
                        $process.WaitForExit()
                        $exitCode = $process.ExitCode
                        $errorText = $errorTask.Result
                        $null = $outputTask.Result
                    }
                    finally
                    {
                        $process.Dispose()
                    }
                }
                finally
                {
                    Stop-Process -Id $model.Id -Force -ErrorAction SilentlyContinue
                }

                $requests = @(if (Test-Path -LiteralPath $requestLog) { Get-Content -LiteralPath $requestLog | ForEach-Object -Process { $_ | ConvertFrom-Json } })
                # Every request carries the conversation so far, so the last one with tool messages holds every tool result.
                $resultRequest = @($requests | Where-Object -FilterScript { @($_.messages | Where-Object -Property role -EQ -Value 'tool').Count -gt 0 }) | Select-Object -Last 1
                $toolResult = @(if ($resultRequest) { @($resultRequest.messages | Where-Object -Property role -EQ -Value 'tool') | ForEach-Object -Process { [string] $_.text } })

                [pscustomobject] @{
                    ExitCode   = $exitCode
                    Error      = $errorText
                    Requests   = $requests.Count
                    ShellRan   = Test-Path -LiteralPath (Join-Path -Path $workspace -ChildPath 'shell-ran.txt') -PathType Leaf
                    Edited     = (Get-Content -LiteralPath $readmePath -Raw) -match 'edited'
                    ToolResult = $toolResult
                }
            }

            $script:approvalCase = @{
                DirectNotSet          = Invoke-ApprovalCase -AllowAll $null -Launcher $null
                DirectOff             = Invoke-ApprovalCase -AllowAll '0' -Launcher $null
                DirectOn              = Invoke-ApprovalCase -AllowAll '1' -Launcher $null
                LauncherOn            = Invoke-ApprovalCase -AllowAll '1' -Launcher '-Agent software-engineer'
                LauncherAllowAllTools = Invoke-ApprovalCase -AllowAll $null -Launcher '-Agent software-engineer -AllowAllTools'
            }

            foreach ($entry in $script:approvalCase.GetEnumerator())
            {
                Write-Information -InformationAction Continue -MessageData ('C7 {0}: exit {1}, {2} model requests, shell ran {3}, edited {4}, web_fetch: {5}' -f $entry.Key, $entry.Value.ExitCode, $entry.Value.Requests, $entry.Value.ShellRan, $entry.Value.Edited, (@($entry.Value.ToolResult)[2] -split "`n")[0])
            }
        }

        It 'C7: sends every model request of <Name> to the scripted model' -ForEach @(
            @{ Name = 'DirectNotSet' }
            @{ Name = 'DirectOff' }
            @{ Name = 'DirectOn' }
            @{ Name = 'LauncherOn' }
            @{ Name = 'LauncherAllowAllTools' }
        ) {
            $case = $script:approvalCase[$Name]

            $case.ExitCode | Should -Be 0 -Because $case.Error
            $case.Requests | Should -BeGreaterOrEqual 5 -Because 'the scripted model answered the prompt and each of the four tool results'
            @($case.ToolResult) | Should -HaveCount 4
        }

        It 'C7: runs Get-Date, which the CLI recognizes as read-only, without approval in <Name>' -ForEach @(
            @{ Name = 'DirectNotSet' }
            @{ Name = 'DirectOff' }
        ) {
            $result = @($script:approvalCase[$Name].ToolResult)[3]

            $result | Should -Not -Match 'Permission denied'
            $result | Should -Match 'completed with exit code 0'
        }

        It 'C7: refuses copilot -p a shell command that writes a file, a file edit, and a web fetch while COPILOT_ALLOW_ALL is <Case>' -ForEach @(
            @{ Case = 'not set'; Name = 'DirectNotSet' }
            @{ Case = '0'; Name = 'DirectOff' }
        ) {
            $case = $script:approvalCase[$Name]

            $case.ShellRan | Should -BeFalse
            $case.Edited | Should -BeFalse
            foreach ($result in @($case.ToolResult)[0..2])
            {
                $result | Should -Match '\APermission denied because no interactive user response was available'
            }
        }

        It 'C7: approves every tool call of copilot -p while COPILOT_ALLOW_ALL is 1' {
            $case = $script:approvalCase['DirectOn']

            $case.ShellRan | Should -BeTrue
            $case.Edited | Should -BeTrue
            @($case.ToolResult)[2] | Should -Not -Match 'Permission denied' -Because 'the fetch passed the approval'
            @($case.ToolResult)[2] | Should -Match 'blocked address' -Because 'the CLI''s own address check refuses loopback, so nothing leaves the machine'
        }

        It 'C7: refuses the same three calls in Start-CopilotCliHome although COPILOT_ALLOW_ALL is 1' {
            $case = $script:approvalCase['LauncherOn']

            $case.ShellRan | Should -BeFalse
            $case.Edited | Should -BeFalse
            foreach ($result in @($case.ToolResult)[0..2])
            {
                $result | Should -Match '\APermission denied because no interactive user response was available'
            }
        }

        It 'C7: pre-approves one run of Start-CopilotCliHome -AllowAllTools although COPILOT_ALLOW_ALL is not set' {
            $case = $script:approvalCase['LauncherAllowAllTools']

            $case.ShellRan | Should -BeTrue
            $case.Edited | Should -BeTrue
            @($case.ToolResult)[2] | Should -Not -Match 'Permission denied'
        }
    }
}
