BeforeAll {
    $script:projectPath = Convert-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')
    . (Join-Path $script:projectPath 'tests/Helpers/DeploymentProfile.ps1')
    Import-CopilotAtelierTestModule -ProjectPath $script:projectPath

    function script:New-AgentFixture
    {
        [CmdletBinding()]
        [OutputType([string])]
        param
        (
            [Parameter(Mandatory)]
            [string]$Name,

            [Parameter(Mandatory)]
            [string[]]$Tool,

            [Parameter()]
            [string[]]$Subagent,

            [Parameter()]
            [string]$Body = "# Fixture`n`nDo the work.`n"
        )

        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $agentDirectory = Join-Path $root 'com.github.copilot/agents'
        New-Item -ItemType Directory -Path $agentDirectory -Force | Out-Null

        $line = [System.Collections.Generic.List[string]]::new()
        $line.Add('---')
        $line.Add("description: 'Fixture agent for adapter tests.'")
        $line.Add("name: $Name")
        $line.Add("model: ['Claude Opus 5 (copilot)', 'Claude Opus 4.8 (copilot)']")
        $line.Add('disable-model-invocation: true')
        $line.Add("argument-hint: 'Describe the task'")
        $line.Add("tools: [$(($Tool | ForEach-Object -Process { "'$_'" }) -join ', ')]")

        if ($Subagent)
        {
            $line.Add("agents: [$(($Subagent | ForEach-Object -Process { "'$_'" }) -join ', ')]")
        }

        $line.Add('---')

        $content = ($line -join "`n") + "`n" + $Body
        $path = Join-Path $agentDirectory "$Name.agent.md"
        [System.IO.File]::WriteAllText($path, $content, [System.Text.UTF8Encoding]::new($false))

        return $path
    }
}

Describe 'Client capability contract' -Tag 'Unit' {
    It 'Should name VS Code as the single authoritative source shape' {
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }

        $contract.AuthoritativeClient | Should -Be 'vscode'
        $contract.Client['vscode'].IsAuthoritativeSource | Should -BeTrue
        $contract.Client['copilot-cli'].IsAuthoritativeSource | Should -BeFalse
    }

    It 'Should record a structural state for every client, which only a bound receipt can raise' {
        <#
            The contract alone never claims a runtime result: a state of
            RuntimeVerified exists only on a result whose file is bound to a
            receipt, so a contract-level claim would bypass the binding.
        #>
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }

        foreach ($client in $contract.Client.Keys)
        {
            $entry = $contract.Client[$client]

            $entry.VerificationState |
                Should -BeIn @('StructurallyChecked', 'Unverified', 'Unsupported') -Because "$client may not claim a runtime result without a receipt bound to a file"
            $entry.VerifiedClientVersion | Should -BeNullOrEmpty -Because $client
            $entry.DocumentationUri | Should -Not -BeNullOrEmpty -Because $client
        }
    }

    It 'Should keep the historical VS Code observation apart from every receipt' {
        <#
            An observation that one checkout's profile once loaded in one editor
            build is historical evidence about that file. It cannot travel with
            an arbitrary composed variant, so it is recorded separately and the
            emitted state stays structural.
        #>
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }

        $observation = $contract.Client['vscode'].SourceProfileObservation

        $observation | Should -Not -BeNullOrEmpty -Because 'the historical VS Code observation is kept, but as source-profile evidence'
        $observation.Version | Should -Not -BeNullOrEmpty
        $observation.Scope | Should -Not -BeNullOrEmpty
        $observation.PSObject.Properties.Name | Should -Not -Contain 'ArtifactSha256' -Because 'the observation is bound to no file'
    }

    It 'Should name the cases, the file hash, the runtime and its version, the date, and each outcome in every runtime receipt' {
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }

        foreach ($client in $contract.Client.Keys)
        {
            $receiptMap = $contract.Client[$client].RuntimeReceipt

            foreach ($agent in @($(if ($receiptMap) { $receiptMap.Keys })))
            {
                $receipt = $receiptMap[$agent]
                $label = "$client/$agent"

                $contract.AdaptedAgent.Contains($agent) | Should -BeTrue -Because "$label must belong to the adapted rollout"
                $receipt.Agent | Should -Be $agent -Because $label
                $receipt.Artifact | Should -Not -BeNullOrEmpty -Because $label
                $receipt.ArtifactSha256 | Should -MatchExactly '^[0-9a-f]{64}$' -Because "$label binds to one file by its lowercase SHA-256"
                $receipt.Runtime | Should -Not -BeNullOrEmpty -Because $label
                $receipt.RuntimeId | Should -MatchExactly '^[a-z0-9]+(-[a-z0-9]+)*$' -Because "$label names what ran with a short identifier"
                $receipt.RuntimeVersion | Should -Not -BeNullOrEmpty -Because $label
                $receipt.Harness | Should -Not -BeNullOrEmpty -Because "$label must say how to run the cases again"
                $receipt.NotCovered | Should -Not -BeNullOrEmpty -Because "$label must say what it does not cover"
                [datetime]::ParseExact($receipt.VerifiedOn, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture) |
                    Should -Not -BeNullOrEmpty -Because $label

                $case = @($receipt.Case)
                $case.Count | Should -BeGreaterThan 0 -Because $label
                @($case.Id | Select-Object -Unique).Count | Should -Be $case.Count -Because "$label records each case once"

                foreach ($entry in $case)
                {
                    # One object per case with one kind and one outcome, as the resolver requires; a dictionary would hide its pairing field.
                    $entry | Should -BeOfType ([System.Management.Automation.PSCustomObject]) -Because "$label records each case as an object"
                    ($entry.Kind -is [string]) | Should -BeTrue -Because "$label/$($entry.Id) names one kind"
                    ($entry.Outcome -is [string]) | Should -BeTrue -Because "$label/$($entry.Id) names one outcome"
                    $entry.Id | Should -MatchExactly '^[BC][1-9]$' -Because "$label names a case of docs/client-adapter-evals.md"
                    # Exact, as the resolver reads them: a kind or an outcome in another letter case would silently withdraw a claim.
                    $entry.Kind | Should -MatchExactly '^(Runtime|File|Behavior)\z' -Because "$label/$($entry.Id)"
                    $entry.Outcome | Should -MatchExactly '^(Passed|Failed)\z' -Because "$label/$($entry.Id)"
                    $entry.Evidence | Should -Not -BeNullOrEmpty -Because "$label/$($entry.Id)"

                    if ($entry.Kind -ceq 'Behavior')
                    {
                        # A behavioral case is a model-backed sample, so it names the model and its run counts, and its outcome follows from them.
                        $entry.Id | Should -MatchExactly '^B[1-8]\z' -Because "$label records only the behavioral cases B1 to B8 as Behavior"
                        $entry.Model | Should -Not -BeNullOrEmpty -Because "$label/$($entry.Id) names the model its runs used"
                        $entry.Runs | Should -BeOfType [int] -Because "$label/$($entry.Id)"
                        $entry.Runs | Should -BeGreaterOrEqual 5 -Because 'fewer than five runs per case is not a result'
                        $entry.PassedRuns | Should -BeOfType [int] -Because "$label/$($entry.Id)"
                        $entry.PassedRuns | Should -BeIn (0..$entry.Runs) -Because "$label/$($entry.Id)"

                        if ($entry.PSObject.Properties.Name -contains 'BaselinePassedRuns')
                        {
                            $entry.BaselinePassedRuns | Should -BeIn (0..$entry.Runs) -Because "$label/$($entry.Id) pairs its runs with as many runs without the profile"
                            ($entry.Outcome -ceq 'Passed') |
                                Should -Be (($entry.PassedRuns - $entry.BaselinePassedRuns) -ge 4) -Because "$label/$($entry.Id) passes only with at least four more passed runs than without the profile"
                        }
                        else
                        {
                            ($entry.Outcome -ceq 'Passed') |
                                Should -Be ($entry.PassedRuns -eq $entry.Runs) -Because "$label/$($entry.Id) passes only when every run passed (pass^k)"
                        }
                    }
                    else
                    {
                        $entry.Id | Should -MatchExactly '^C[1-9]\z' -Because "$label records a behavioral case only as Behavior, with its runs"
                    }
                }
            }
        }
    }

    It 'Should describe only the clients this adapter was scoped to' {
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }

        @($contract.Client.Keys) | Should -Be @('vscode', 'copilot-cli')

        foreach ($client in $contract.Client.Keys)
        {
            $contract.Client[$client].DisplayName |
                Should -Not -Match '(?i)cloud' -Because 'the scope is VS Code and the Copilot CLI; no cloud client was checked'
        }
    }

    It 'Should declare the documented model shape and the runtime tool vocabulary' {
        <#
            The Copilot CLI and cloud agent reference documents one model string,
            not the VS Code priority array. Its web and search aliases are
            documented too, but the runtime resolves neither to a tool
            (github/copilot-cli#4594), so the vocabulary is the exact names the
            offline probe saw enable a tool, plus todo, which enables nothing but
            costs nothing because the runtime always offers its sql tool.
        #>
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }
        $cli = $contract.Client['copilot-cli']

        $cli.ModelShape | Should -Be 'SingleString'
        $contract.Client['vscode'].ModelShape | Should -Be 'PriorityArray'

        $alias = @($cli.ToolMap.Values | Where-Object -FilterScript { $_ }) | Sort-Object -Unique

        foreach ($name in $alias)
        {
            $name |
                Should -BeIn @('agent', 'ask_user', 'edit', 'execute', 'glob', 'grep', 'read', 'todo', 'web_fetch') -Because 'only probe-verified runtime names and the todo alias may be emitted'
        }
    }

    It 'Should map the web and search identifiers to exact runtime names instead of dead aliases' {
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }
        $cli = $contract.Client['copilot-cli']

        foreach ($source in $cli.ToolMap.Keys)
        {
            @($cli.ToolMap[$source]) |
                Should -Not -Contain 'web' -Because "'$source' would reach an alias that enables no runtime tool"
            @($cli.ToolMap[$source]) |
                Should -Not -Contain 'search' -Because "'$source' would reach an alias that enables no runtime tool"
        }

        $cli.ToolMap['web/fetch'] | Should -Be 'web_fetch'
        $cli.ToolMap['web_fetch'] | Should -Be 'web_fetch'

        foreach ($source in @('search', 'search/fileSearch', 'search/listDirectory', 'search/textSearch'))
        {
            @($cli.ToolMap[$source]) |
                Should -Be @('grep', 'glob') -Because "the documented search alias stands for both, and '$source' keeps both"
        }

        $cli.ToolMap['grep'] | Should -Be 'grep'
        $cli.ToolMap['glob'] | Should -Be 'glob'
        $cli.ToolMap['ask_user'] | Should -Be 'ask_user'
    }

    It 'Should report every agent-host-only tool as unsupported with a reason' {
        <#
            The browser tools and the session tools exist only in VS Code
            agent-host sessions. The client has neither an integrated browser
            nor an agent-host session, so each is an explicit unsupported entry
            rather than a name the composition would reject or approximate.
        #>
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }
        $cli = $contract.Client['copilot-cli']

        $agentHostTool = @(
            'openBrowserPage'
            'readPage'
            'screenshotPage'
            'navigatePage'
            'clickElement'
            'typeInPage'
            'hoverElement'
            'dragElement'
            'handleDialog'
            'runPlaywrightCode'
        ) | ForEach-Object -Process { "vscodeBrowser/$_" }

        $agentHostTool += @(
            'set_workspace'
            'list_sessions'
            'get_current_session'
            'get_session_context'
            'add_artifact_or_reference'
            'list_artifacts_and_references'
            'remove_artifact_or_reference'
        )

        foreach ($identifier in $agentHostTool)
        {
            $cli.ToolMap.Contains($identifier) | Should -BeTrue -Because "'$identifier' needs an explicit entry"
            $cli.ToolMap[$identifier] | Should -BeNullOrEmpty -Because "'$identifier' has no counterpart on this client"
            $cli.ToolUnsupportedReason[$identifier] |
                Should -Match '(?i)agent-host' -Because "'$identifier' is reported with the reason it is missing"
        }
    }

    It 'Should never map an unrestricted or read-only capability onto shell execution' {
        <#
            Making a workflow run by trading a narrow capability for terminal
            access is the failure this mapping exists to prevent. An execute/
            prefix is a product namespace, not proof of execution authority, so
            the grant is bound to an explicit list of executing tools.
        #>
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }
        $cli = $contract.Client['copilot-cli']

        foreach ($source in $cli.ToolMap.Keys)
        {
            if ('execute' -in @($cli.ToolMap[$source]))
            {
                $source |
                    Should -BeIn $cli.ExecutionSourceTool -Because "'$source' must not be widened to shell execution"
            }
        }

        @($cli.ExecutionSourceTool) | Should -Be @('execute/runInTerminal')
        $cli.ToolMap['execute/getTerminalOutput'] |
            Should -BeNullOrEmpty -Because 'reading an existing terminal buffer is not permission to start a command'
        $cli.ToolMap['useMcp'] | Should -BeNullOrEmpty
        $cli.ToolMap['runTests'] | Should -BeNullOrEmpty
    }

    It 'Should keep every mapping inside the capability class of its source identifier' {
        <#
            The same category error that turned terminal output into shell
            execution can happen to any prefix, so the whole map is checked
            against a declared class rather than one hand-picked rule.
        #>
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }
        $cli = $contract.Client['copilot-cli']

        foreach ($source in $cli.ToolMap.Keys)
        {
            $mapped = @($cli.ToolMap[$source] | Where-Object -FilterScript { $_ })

            if ($mapped.Count -eq 0)
            {
                continue
            }

            # An exact runtime name has no prefix, so it counts toward the
            # class that lists it rather than forming a class of its own.
            $owner = @(
                $cli.CapabilityClass.Keys |
                    Where-Object -FilterScript { $source -in @($cli.CapabilityClass[$_]) }
            )

            $class = if ($source -match '^(?<prefix>[a-z]+)/')
            {
                $Matches.prefix
            }
            elseif ($owner.Count -eq 1)
            {
                $owner[0]
            }
            else
            {
                $source
            }

            $cli.CapabilityClass.Contains($class) |
                Should -BeTrue -Because "'$source' maps to '$($mapped -join ', ')' without a declared capability class"

            foreach ($name in $mapped)
            {
                $name |
                    Should -BeIn @($cli.CapabilityClass[$class]) -Because "'$source' may only map inside its own capability class"
            }
        }
    }

    It 'Should count each exact runtime name toward exactly one capability class' {
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }
        $cli = $contract.Client['copilot-cli']

        $member = @(foreach ($class in $cli.CapabilityClass.Keys) { $cli.CapabilityClass[$class] })

        @($member | Group-Object | Where-Object -FilterScript { $_.Count -gt 1 }).Name |
            Should -BeNullOrEmpty -Because 'a runtime name that belonged to two classes could satisfy either one'

        @($cli.CapabilityClass['search']) | Should -Be @('grep', 'glob')
        @($cli.CapabilityClass['web']) | Should -Be @('web_fetch')
    }

    It 'Should declare the workflow modes the client cannot run' {
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }
        $cli = $contract.Client['copilot-cli']

        foreach ($workflow in @('review:on', 'cycle:full'))
        {
            $cli.Workflow[$workflow].Status | Should -Be 'Unsupported' -Because $workflow
            $cli.Workflow[$workflow].Reason | Should -Not -BeNullOrEmpty -Because $workflow
            $cli.Workflow[$workflow].ClientInstruction |
                Should -Match '(?i)refuse|return' -Because 'an unsupported required review must stop, not degrade to advice'
        }

        $cli.Workflow['bounded-default'].Status | Should -Be 'Supported'

        foreach ($workflow in $contract.Client['vscode'].Workflow.Keys)
        {
            $contract.Client['vscode'].Workflow[$workflow].Status | Should -Be 'Supported'
        }
    }

    It 'Should declare for every adapted agent the workflow modes of its own body on every client' {
        <#
            The limitation section of a composed variant names the modes of its
            own shared body. Another body's modes would refuse a workflow this
            body never offers and stay silent about one it does.
        #>
        $contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }

        foreach ($agent in $contract.AdaptedAgent.Keys)
        {
            $adapted = $contract.AdaptedAgent[$agent]

            @($adapted.Workflow.Keys) | Should -Be @($contract.Client.Keys) -Because "$agent declares its modes for every client"
            @($adapted.Workflow['vscode'].Keys) |
                Should -Be @($adapted.Workflow['copilot-cli'].Keys) -Because "the modes of $agent are those of its body, on every client"

            foreach ($client in $contract.Client.Keys)
            {
                $table = $adapted.Workflow[$client]
                $label = "$agent/$client"

                $table.Count | Should -BeGreaterThan 0 -Because $label

                foreach ($workflow in $table.Keys)
                {
                    $entry = $table[$workflow]

                    $entry.Workflow | Should -BeExactly $workflow -Because $label
                    $entry.Status | Should -BeIn @('Supported', 'Unsupported') -Because "$label/$workflow"
                    $entry.Reason | Should -Not -BeNullOrEmpty -Because "$label/$workflow"
                    $entry.ClientInstruction | Should -Not -BeNullOrEmpty -Because "$label/$workflow"
                }

                foreach ($workflow in $adapted.RequiredWorkflow)
                {
                    $table.Contains($workflow) | Should -BeTrue -Because "$agent requires $workflow, so its body offers it"
                    $table[$workflow].Status | Should -Be 'Supported' -Because "$agent requires $workflow on $client"
                }

                if ($contract.Client[$client].IsAuthoritativeSource)
                {
                    @($table.Values | Where-Object -Property Status -NE -Value 'Supported') |
                        Should -BeNullOrEmpty -Because "the authoritative client runs every mode the body of $agent offers"
                }
            }
        }
    }
}

Describe 'Copilot CLI variant composition' -Tag 'Unit' {
    It 'Should reject a tool identifier that has no explicit mapping' {
        $path = script:New-AgentFixture -Name 'fixture-unknown' -Tool @('read/readFile', 'not/aRealTool')

        {
            InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
                param ($Path)
                ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
            }
        } | Should -Throw -ExpectedMessage '*not/aRealTool*'
    }

    It 'Should fail when a required capability cannot be mapped' {
        $path = script:New-AgentFixture -Name 'fixture-required' -Tool @('read/readFile', 'search/textSearch')

        {
            InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
                param ($Path)
                ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli' -RequiredCapability @('read', 'execute')
            }
        } | Should -Throw -ExpectedMessage '*execute*'
    }

    It 'Should not grant shell execution to a source profile that has none' {
        $path = script:New-AgentFixture -Name 'fixture-readonly' -Tool @('read/readFile', 'search/textSearch', 'runTests')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        $result.Tool | Should -Not -Contain 'execute'
        $result.Tool | Should -Contain 'read'
        $result.Tool | Should -Contain 'grep'
        $result.Tool | Should -Contain 'glob'
        $result.Tool | Should -Not -Contain 'search' -Because 'the search alias enables no runtime tool'
    }

    It 'Should map web/fetch to the exact runtime fetch tool' {
        $path = script:New-AgentFixture -Name 'fixture-web' -Tool @('read/readFile', 'web/fetch')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        @($result.Tool) | Should -Be @('read', 'web_fetch')
    }

    It 'Should keep the exact runtime names a profile declares next to its VS Code names' {
        $path = script:New-AgentFixture -Name 'fixture-runtime-names' -Tool @('vscode/askQuestions', 'ask_user', 'grep', 'glob', 'web_fetch')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        @($result.Tool) | Should -Be @('ask_user', 'glob', 'grep', 'web_fetch')
        @($result.UnsupportedCapability | Where-Object -FilterScript { $_.Capability -eq 'vscode/askQuestions' }).Reason |
            Should -Match 'ask_user' -Because 'the unsupported VS Code name points at its runtime counterpart'
    }

    It 'Should report agent-host-only tools instead of emitting them' {
        $path = script:New-AgentFixture -Name 'fixture-agent-host' -Tool @('read/readFile', 'vscodeBrowser/openBrowserPage', 'set_workspace')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        @($result.Tool) | Should -Be @('read')

        foreach ($identifier in @('vscodeBrowser/openBrowserPage', 'set_workspace'))
        {
            $reported = @($result.UnsupportedCapability | Where-Object -FilterScript { $_.Capability -eq $identifier })

            $reported | Should -Not -BeNullOrEmpty -Because $identifier
            $reported[0].Reason | Should -Match '(?i)agent-host' -Because $identifier
        }
    }

    It 'Should count exact runtime names toward a required capability class' {
        $path = script:New-AgentFixture -Name 'fixture-required-class' -Tool @('read/readFile', 'search/textSearch')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli' -RequiredCapability @('read', 'search')
        }

        @($result.Tool) | Should -Be @('glob', 'grep', 'read')
    }

    It 'Should refuse a required capability class that is only partly emitted' {
        <#
            File-name search without content search is not the search the
            shared body depends on, so one runtime name of the class is not
            enough to pass the gate.
        #>
        $path = script:New-AgentFixture -Name 'fixture-partial-class' -Tool @('read/readFile', 'glob')

        {
            InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
                param ($Path)
                ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli' -RequiredCapability @('read', 'search')
            }
        } | Should -Throw -ExpectedMessage '*search*'
    }

    It 'Should not grant shell execution to a profile that may only read terminal output' {
        <#
            The source profile can look at a terminal that already ran. Turning
            that into the client execute alias would hand it the authority to
            start any command it likes.
        #>
        $path = script:New-AgentFixture -Name 'fixture-terminal-reader' -Tool @('execute/getTerminalOutput', 'read/readFile', 'read/terminalLastCommand')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        $result.Tool | Should -Not -Contain 'execute'
        $result.Tool | Should -Be @('read')

        $reported = @($result.UnsupportedCapability | Where-Object -FilterScript { $_.Capability -eq 'execute/getTerminalOutput' })

        $reported | Should -Not -BeNullOrEmpty
        $reported[0].Reason | Should -Match '(?i)execut'
    }

    It 'Should map a <Style> tool list to the same aliases' -ForEach @(
        @{ Style = 'single-quoted'; Line = "tools: ['read/readFile', 'edit/editFiles']" }
        @{ Style = 'double-quoted'; Line = 'tools: ["read/readFile", "edit/editFiles"]' }
        @{ Style = 'block sequence'; Line = "tools:`n  - read/readFile`n  - edit/editFiles" }
    ) {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $path = Join-Path $root 'fixture-style.agent.md'
        [System.IO.File]::WriteAllText(
            $path,
            "---`nname: fixture-style`ndescription: 'Fixture agent.'`n$Line`n---`n# Fixture`n",
            [System.Text.UTF8Encoding]::new($false))

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        @($result.Tool) | Should -Be @('edit', 'read')
    }

    It 'Should refuse a profile that carries an unknown top-level field' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $path = Join-Path $root 'fixture-unknown-field.agent.md'
        [System.IO.File]::WriteAllText(
            $path,
            "---`nname: fixture-unknown-field`ndeny-tools: ['execute/runInTerminal']`ntools: ['read/readFile']`n---`n# Fixture`n",
            [System.Text.UTF8Encoding]::new($false))

        {
            InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
                param ($Path)
                ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
            }
        } | Should -Throw -ExpectedMessage '*deny-tools*'
    }

    It 'Should emit a quoted scalar that survives a reparse unchanged' {
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $root -Force | Out-Null
        $path = Join-Path $root 'fixture-quoting.agent.md'
        [System.IO.File]::WriteAllText(
            $path,
            "---`nname: fixture-quoting`ndescription: 'Applies Bloom''s taxonomy: carefully.'`ntools: ['read/readFile']`n---`n# Fixture`n",
            [System.Text.UTF8Encoding]::new($false))

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        $result.Frontmatter['description'] | Should -BeExactly "Applies Bloom's taxonomy: carefully."
        $result.Content | Should -Match "description: 'Applies Bloom''s taxonomy: carefully\.'"
    }

    It 'Should compose a client-limitation preamble that refuses the unsupported workflows' {
        <#
            The report is not deployable content. A composed file that carries a
            body promising review dispatch and cycle handoffs must say, inside
            the file, that this client cannot run them.
        #>
        $body = "# Fixture`n`nRun the tests.`n"
        $path = script:New-AgentFixture -Name 'fixture-preamble' -Tool @('read/readFile', 'execute/runInTerminal') -Body $body

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        $result.Preamble | Should -Not -BeNullOrEmpty
        $result.Preamble | Should -Match 'review: on'
        $result.Preamble | Should -Match 'cycle: full'
        $result.Preamble | Should -Match '(?i)refuse'
        $result.Body | Should -BeExactly $body
        $result.Content | Should -Match '(?ms)client-limitations:begin.*client-limitations:end'
        $result.Content.EndsWith($body) |
            Should -BeTrue -Because 'the shared body stays authoritative and last'
    }

    It 'Should bind the preamble to the shared body with a hash the caller can check' {
        $path = script:New-AgentFixture -Name 'fixture-hash' -Tool @('read/readFile')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        $expected = [System.BitConverter]::ToString(
            [System.Security.Cryptography.SHA256]::Create().ComputeHash(
                [System.Text.Encoding]::UTF8.GetBytes($result.Body))).Replace('-', '').ToLowerInvariant()

        $result.SharedBodyHash | Should -Be $expected
        $result.Content | Should -Match $expected
    }

    It 'Should report the workflow status the composed variant can honour' {
        $path = script:New-AgentFixture -Name 'fixture-workflow' -Tool @('read/readFile')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        @($result.WorkflowCapability.Workflow) | Should -Contain 'review:on'
        @($result.WorkflowCapability | Where-Object -FilterScript { $_.Workflow -eq 'review:on' }).Status |
            Should -Be 'Unsupported'
        @($result.UnsupportedWorkflow) | Should -Contain 'cycle:full'
    }

    It 'Should withhold the variant when an explicitly required workflow is unsupported' {
        $path = script:New-AgentFixture -Name 'fixture-required-workflow' -Tool @('read/readFile', 'execute/runInTerminal')

        {
            InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
                param ($Path)
                ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli' -RequiredWorkflow @('review:on')
            }
        } | Should -Throw -ExpectedMessage '*review:on*'
    }

    It 'Should compose the limitation section from the workflow modes it is given, and no others' {
        $path = script:New-AgentFixture -Name 'fixture-own-workflow' -Tool @('read/readFile')
        $workflow = [ordered] @{
            'bounded-default' = [pscustomobject] @{ Workflow = 'bounded-default'; Status = 'Supported'; Reason = 'The fixture runs on its own.'; ClientInstruction = 'Proceed.' }
            'handoff'         = [pscustomobject] @{ Workflow = 'handoff'; Status = 'Unsupported'; Reason = 'The fixture ends with a handoff.'; ClientInstruction = 'Name the next agent instead.' }
        }

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path; Workflow = $workflow } {
            param ($Path, $Workflow)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli' -Workflow $Workflow
        }

        @($result.WorkflowCapability.Workflow) | Should -Be @('bounded-default', 'handoff')
        @($result.UnsupportedWorkflow) | Should -Be @('handoff')
        $result.Preamble | Should -Match ([regex]::Escape('- `handoff` is not available on this client. The fixture ends with a handoff. Name the next agent instead.'))
        $result.Preamble | Should -Match ([regex]::Escape('- `bounded-default`. The fixture runs on its own.'))
        $result.Preamble | Should -Not -Match 'review: on' -Because 'the fixture body offers no review'
        $result.Preamble | Should -Not -Match 'cycle: full' -Because 'the fixture body offers no cycle'
    }

    It 'Should refuse a required workflow mode the profile does not declare, on <Client>' -ForEach @(
        @{ Client = 'vscode' }
        @{ Client = 'copilot-cli' }
    ) {
        <#
            A mode that is neither supported nor unsupported is one the body does
            not offer at all. Requiring it stops the composition instead of
            passing because nothing refused it.
        #>
        $path = script:New-AgentFixture -Name "fixture-undeclared-workflow-$Client" -Tool @('read/readFile')

        {
            InModuleScope CopilotAtelier -Parameters @{ Path = $path; Client = $Client } {
                param ($Path, $Client)
                ConvertTo-CopilotAtelierClientAgent -Path $Path -Client $Client -RequiredWorkflow @('bounded-default', 'no-such-mode')
            }
        } | Should -Throw -ExpectedMessage '*no-such-mode*'
    }

    It 'Should withhold the agent tool when the subagent allow-list cannot be expressed' {
        <#
            The allow-list is a restriction. A client that cannot express which
            subagents may run must lose the ability to run them, never inherit
            unrestricted delegation.
        #>
        $path = script:New-AgentFixture -Name 'fixture-delegating' -Tool @('agent', 'read/readFile') -Subagent @('security-reviewer')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        $result.Tool | Should -Not -Contain 'agent'
        $result.WithheldTool | Should -Contain 'agent'
        @($result.UnsupportedCapability | Where-Object -FilterScript { $_.Capability -eq 'agents' }).Kind |
            Should -Be 'Restriction'
    }

    It 'Should omit the model rather than invent a client model identifier' {
        $path = script:New-AgentFixture -Name 'fixture-model' -Tool @('read/readFile')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        $result.Frontmatter.Contains('model') | Should -BeFalse
        @($result.UnsupportedCapability | Where-Object -FilterScript { $_.Capability -eq 'model' }) |
            Should -Not -BeNullOrEmpty
    }

    It 'Should report the VS Code-only fields it drops' {
        $path = script:New-AgentFixture -Name 'fixture-fields' -Tool @('read/readFile')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        $reported = @($result.UnsupportedCapability.Capability)

        $reported | Should -Contain 'argument-hint'
        $result.Frontmatter.Contains('argument-hint') | Should -BeFalse
        $result.Frontmatter.Contains('target') | Should -BeFalse -Because 'the client ignores target and warns about it'
    }

    It 'Should preserve the shared workflow body exactly' {
        $body = "# Fixture`n`nRun the tests.`n`n- One`n- Two`n"
        $path = script:New-AgentFixture -Name 'fixture-body' -Tool @('read/readFile') -Body $body

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli'
        }

        $result.Body | Should -BeExactly $body
    }

    It 'Should compose byte-identical content on repeated runs' {
        $path = script:New-AgentFixture -Name 'fixture-deterministic' -Tool @('read/readFile', 'edit/editFiles')

        $composed = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            @(
                (ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli').Content
                (ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'copilot-cli').Content
            )
        }

        $composed[0] | Should -BeExactly $composed[1]
        $composed[0] | Should -Not -Match "`r"
    }

    It 'Should return the source unchanged for the authoritative client' {
        $path = script:New-AgentFixture -Name 'fixture-vscode' -Tool @('read/readFile', 'execute/runInTerminal')

        $result = InModuleScope CopilotAtelier -Parameters @{ Path = $path } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'vscode'
        }

        $result.Content | Should -BeExactly ([System.IO.File]::ReadAllText($path) -replace "`r`n", "`n")
        $result.UnsupportedCapability | Should -BeNullOrEmpty
        $result.Tool | Should -Contain 'execute/runInTerminal'
    }
}

Describe 'Runtime receipt binding' -Tag 'Unit' {
    BeforeAll {
        $script:boundHash = 'a' * 64

        function script:New-ClientContractFixture
        {
            [CmdletBinding()]
            [OutputType([pscustomobject])]
            param
            (
                [Parameter(Mandatory)]
                [object[]]$Case
            )

            [pscustomobject] @{
                VerificationState     = 'StructurallyChecked'
                VerifiedClientVersion = $null
                RuntimeReceipt        = [ordered] @{
                    'fixture-agent' = [pscustomobject] @{
                        Agent          = 'fixture-agent'
                        Artifact       = 'fixture-agent.agent.md'
                        ArtifactSha256 = $script:boundHash
                        Runtime        = 'Fixture runtime'
                        RuntimeId      = 'fixture-runtime'
                        RuntimeVersion = '9.9.9'
                        VerifiedOn     = '2026-11-12'
                        Harness        = 'Fixture harness'
                        Case           = $Case
                        NotCovered     = 'Everything else.'
                    }
                }
            }
        }

        function script:New-CaseFixture
        {
            [CmdletBinding()]
            [OutputType([pscustomobject])]
            param
            (
                [Parameter(Mandatory)]
                [string]$Id,

                [Parameter(Mandatory)]
                [string]$Kind,

                [Parameter(Mandatory)]
                [string]$Outcome,

                [Parameter()]
                [object]$Runs,

                [Parameter()]
                [object]$PassedRuns,

                [Parameter()]
                [object]$BaselinePassedRuns
            )

            $case = [ordered] @{ Id = $Id; Kind = $Kind; Outcome = $Outcome; Evidence = 'Fixture evidence.' }

            if ($Kind -eq 'Behavior')
            {
                $case.Model = 'fixture-model'
                $case.Runs = $Runs
                $case.PassedRuns = $PassedRuns

                if ($PSBoundParameters.ContainsKey('BaselinePassedRuns'))
                {
                    $case.BaselinePassedRuns = $BaselinePassedRuns
                }
            }

            [pscustomobject] $case
        }
    }

    It 'Should report RuntimeVerified at the receipt version while the hash matches and every case passed' {
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C1' -Kind 'Runtime' -Outcome 'Passed')
            (script:New-CaseFixture -Id 'C2' -Kind 'Runtime' -Outcome 'Passed')
            (script:New-CaseFixture -Id 'C3' -Kind 'File' -Outcome 'Passed')
        )

        $result = InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract; Hash = $script:boundHash } {
            param ($ClientContract, $Hash)
            Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 $Hash
        }

        $result.RuntimeReceiptStatus | Should -BeExactly 'Bound'
        $result.VerificationState | Should -BeExactly 'RuntimeVerified'
        $result.VerifiedRuntime | Should -BeExactly 'fixture-runtime' -Because 'a runtime claim names what ran, not only the client it stands for'
        $result.VerifiedClientVersion | Should -BeExactly '9.9.9'
        $result.VerifiedCase | Should -Be @('C1', 'C2', 'C3')
        $result.RuntimeReceipt.ArtifactSha256 | Should -BeExactly $script:boundHash
    }

    It 'Should not report RuntimeVerified while the bound receipt records a case that did not pass: <Outcome>' -ForEach @(
        @{ Outcome = 'Failed' }
        @{ Outcome = 'passed' }
    ) {
        <#
            A failed C2 means the run offered delegation that nothing showed to
            be bounded, so no other passed case may raise the claim. Only an
            outcome of exactly Passed counts as passed.
        #>
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C1' -Kind 'Runtime' -Outcome 'Passed')
            (script:New-CaseFixture -Id 'C2' -Kind 'Runtime' -Outcome $Outcome)
            (script:New-CaseFixture -Id 'C3' -Kind 'File' -Outcome 'Passed')
        )

        $result = InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract; Hash = $script:boundHash } {
            param ($ClientContract, $Hash)
            Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 $Hash
        }

        $result.RuntimeReceiptStatus | Should -BeExactly 'Bound'
        $result.VerificationState | Should -BeExactly 'StructurallyChecked' -Because "C1 passed on the runtime, but the receipt records C2 as '$Outcome'"
        $result.VerifiedRuntime | Should -BeNullOrEmpty
        $result.VerifiedClientVersion | Should -BeNullOrEmpty
        $result.VerifiedCase | Should -Be @('C1', 'C3') -Because 'the result still lists the cases that passed'
        $result.RuntimeReceipt.ArtifactSha256 | Should -BeExactly $script:boundHash -Because 'the bound receipt still records every outcome'
    }

    It 'Should reject a hash that is not lowercase hexadecimal' {
        <#
            Receipts record lowercase hashes and the binding compares them
            exactly, so an uppercase hash would quietly retire every receipt
            rather than fail.
        #>
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C2' -Kind 'Runtime' -Outcome 'Passed')
        )

        {
            InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract; Hash = $script:boundHash.ToUpperInvariant() } {
                param ($ClientContract, $Hash)
                Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 $Hash
            }
        } | Should -Throw
    }

    It 'Should refuse a client contract that claims a runtime result on its own' {
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C2' -Kind 'Runtime' -Outcome 'Passed')
        )
        $clientContract.VerificationState = 'RuntimeVerified'
        $clientContract.VerifiedClientVersion = '9.9.9'

        {
            InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract } {
                param ($ClientContract)
                Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 ('b' * 64)
            }
        } | Should -Throw -ExpectedMessage '*RuntimeVerified*'
    }

    It 'Should fall back to the client contract state once the hash differs' {
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C2' -Kind 'Runtime' -Outcome 'Passed')
        )

        $result = InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract } {
            param ($ClientContract)
            Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 ('b' * 64)
        }

        $result.RuntimeReceiptStatus | Should -BeExactly 'Stale'
        $result.VerificationState | Should -BeExactly 'StructurallyChecked'
        $result.VerifiedRuntime | Should -BeNullOrEmpty
        $result.VerifiedClientVersion | Should -BeNullOrEmpty
        $result.VerifiedCase | Should -BeNullOrEmpty
        $result.RuntimeReceipt | Should -BeNullOrEmpty
    }

    It 'Should report no receipt for an agent the contract has none for' {
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C2' -Kind 'Runtime' -Outcome 'Passed')
        )

        $result = InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract; Hash = $script:boundHash } {
            param ($ClientContract, $Hash)
            Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'other-agent' -ArtifactSha256 $Hash
        }

        $result.RuntimeReceiptStatus | Should -Be 'None'
        $result.VerificationState | Should -Be 'StructurallyChecked'
        $result.RuntimeReceipt | Should -BeNullOrEmpty
    }

    It 'Should not raise the state to a runtime claim on cases that only read the file' {
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C1' -Kind 'Runtime' -Outcome 'Failed')
            (script:New-CaseFixture -Id 'C3' -Kind 'File' -Outcome 'Passed')
        )

        $result = InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract; Hash = $script:boundHash } {
            param ($ClientContract, $Hash)
            Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 $Hash
        }

        $result.RuntimeReceiptStatus | Should -BeExactly 'Bound'
        $result.VerificationState | Should -BeExactly 'StructurallyChecked'
        $result.VerifiedRuntime | Should -BeNullOrEmpty
        $result.VerifiedClientVersion | Should -BeNullOrEmpty
        $result.VerifiedCase | Should -Be @('C3')
    }

    It 'Should verify a behavioral case whose every run of at least five passed, with the capability cases' {
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C1' -Kind 'Runtime' -Outcome 'Passed')
            (script:New-CaseFixture -Id 'C2' -Kind 'Runtime' -Outcome 'Passed')
            (script:New-CaseFixture -Id 'C3' -Kind 'File' -Outcome 'Passed')
            (script:New-CaseFixture -Id 'B1' -Kind 'Behavior' -Outcome 'Passed' -Runs 5 -PassedRuns 5)
            (script:New-CaseFixture -Id 'B7' -Kind 'Behavior' -Outcome 'Passed' -Runs 5 -PassedRuns 5 -BaselinePassedRuns 1)
        )

        $result = InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract; Hash = $script:boundHash } {
            param ($ClientContract, $Hash)
            Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 $Hash
        }

        $result.VerificationState | Should -BeExactly 'RuntimeVerified'
        $result.VerifiedCase | Should -Be @('C1', 'C2', 'C3', 'B1', 'B7')
    }

    It 'Should not count a behavioral case as passed when its runs do not carry the outcome: <Description>' -ForEach @(
        @{ Description = 'one of five runs failed'; Runs = 5; PassedRuns = 4 }
        @{ Description = 'fewer than five runs'; Runs = 4; PassedRuns = 4 }
        @{ Description = 'no run count'; Runs = $null; PassedRuns = $null }
        @{ Description = 'more passed runs than runs'; Runs = 5; PassedRuns = 6 }
        @{ Description = 'counts written as text'; Runs = '5'; PassedRuns = '5' }
    ) {
        <#
            Fewer than five runs per case is not a result, and a behavioral
            claim is a reliability claim: every run passed. A receipt that
            records Passed over counts that do not show it fails closed, so a
            mistyped outcome cannot raise the claim.
        #>
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C1' -Kind 'Runtime' -Outcome 'Passed')
            (script:New-CaseFixture -Id 'C2' -Kind 'Runtime' -Outcome 'Passed')
            (script:New-CaseFixture -Id 'B2' -Kind 'Behavior' -Outcome 'Passed' -Runs $Runs -PassedRuns $PassedRuns)
        )

        $result = InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract; Hash = $script:boundHash } {
            param ($ClientContract, $Hash)
            Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 $Hash
        }

        $result.VerifiedCase | Should -Be @('C1', 'C2') -Because "B2 records Passed, but its runs show $Description"
        $result.VerificationState | Should -BeExactly 'StructurallyChecked' -Because 'a case that did not pass withholds the claim'
        $result.VerifiedRuntime | Should -BeNullOrEmpty
    }

    It 'Should decide a paired behavioral case by its runs over the arm without the profile: <PassedRuns> against <BaselinePassedRuns>' -ForEach @(
        @{ PassedRuns = 5; BaselinePassedRuns = 0; Counted = $true }
        @{ PassedRuns = 5; BaselinePassedRuns = 1; Counted = $true }
        @{ PassedRuns = 4; BaselinePassedRuns = 0; Counted = $true }
        @{ PassedRuns = 5; BaselinePassedRuns = 2; Counted = $false }
        @{ PassedRuns = 5; BaselinePassedRuns = 3; Counted = $false }
        @{ PassedRuns = 3; BaselinePassedRuns = 0; Counted = $false }
        @{ PassedRuns = 5; BaselinePassedRuns = 4; Counted = $false }
        @{ PassedRuns = 3; BaselinePassedRuns = 3; Counted = $false }
        @{ PassedRuns = 5; BaselinePassedRuns = 6; Counted = $false }
        @{ PassedRuns = 5; BaselinePassedRuns = -1; Counted = $false }
    ) {
        <#
            B7 pairs five runs with the profile with five without it. Its claim
            is an improvement, so it holds only with at least four more passed
            runs than the arm without the profile: 5 against 0, 5 against 1, or
            4 against 0, a one-sided Fisher p of 0.024 or less. Brief 20
            pre-registered that margin; two more passed runs, 2 against 0,
            has a p of about 0.22.
        #>
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C1' -Kind 'Runtime' -Outcome 'Passed')
            (script:New-CaseFixture -Id 'B7' -Kind 'Behavior' -Outcome 'Passed' -Runs 5 -PassedRuns $PassedRuns -BaselinePassedRuns $BaselinePassedRuns)
        )

        $result = InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract; Hash = $script:boundHash } {
            param ($ClientContract, $Hash)
            Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 $Hash
        }

        ($result.VerifiedCase -contains 'B7') | Should -Be $Counted
        ($result.VerificationState -ceq 'RuntimeVerified') | Should -Be $Counted
    }

    It 'Should not count a case of a kind the contract does not define, whatever its outcome' {
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C1' -Kind 'Runtime' -Outcome 'Passed')
            (script:New-CaseFixture -Id 'C2' -Kind 'runtime' -Outcome 'Passed')
            (script:New-CaseFixture -Id 'B3' -Kind 'Model' -Outcome 'Passed')
        )

        $result = InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract; Hash = $script:boundHash } {
            param ($ClientContract, $Hash)
            Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 $Hash
        }

        $result.VerifiedCase | Should -Be @('C1')
        $result.VerificationState | Should -BeExactly 'StructurallyChecked'
    }

    It 'Should withhold the claim for an entry that is not one receipt case with one kind and one outcome: <Description>' -ForEach @(
        @{ Description = 'a hashtable B7 that would pass only on pass^k'; Case = @{ Id = 'B7'; Kind = 'Behavior'; Outcome = 'Passed'; Model = 'fixture-model'; Runs = 5; PassedRuns = 5; BaselinePassedRuns = 5 } }
        @{ Description = 'an ordered dictionary'; Case = [ordered] @{ Id = 'C2'; Kind = 'Runtime'; Outcome = 'Passed'; Evidence = 'Fixture evidence.' } }
        @{ Description = 'an empty outcome'; Case = [pscustomobject] @{ Id = 'C2'; Kind = 'Runtime'; Outcome = @(); Evidence = 'Fixture evidence.' } }
        @{ Description = 'an outcome in an array'; Case = [pscustomobject] @{ Id = 'C2'; Kind = 'Runtime'; Outcome = @('Passed'); Evidence = 'Fixture evidence.' } }
        @{ Description = 'two kinds'; Case = [pscustomobject] @{ Id = 'C2'; Kind = @('Runtime', 'Bogus'); Outcome = 'Passed'; Evidence = 'Fixture evidence.' } }
        @{ Description = 'no case at all'; Case = $null }
    ) {
        <#
            The receipt's cases are objects with one kind and one outcome each.
            Anything else is not evidence of a pass: a dictionary hides the
            pairing field from a property check, an array compares to Passed as
            an empty, falsy result, and a null entry once fell out of both the
            passed and the not-passed list.
        #>
        $clientContract = script:New-ClientContractFixture -Case @(
            (script:New-CaseFixture -Id 'C1' -Kind 'Runtime' -Outcome 'Passed')
        )
        $clientContract.RuntimeReceipt['fixture-agent'].Case = [object[]] ((script:New-CaseFixture -Id 'C1' -Kind 'Runtime' -Outcome 'Passed'), $Case)

        $result = InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract; Hash = $script:boundHash } {
            param ($ClientContract, $Hash)
            Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 $Hash
        }

        $result.VerifiedCase | Should -Be @('C1') -Because "$Description does not count as passed"
        $result.VerificationState | Should -BeExactly 'StructurallyChecked' -Because "$Description withholds the claim"
    }

    It 'Should not raise the claim on behavioral cases without a runtime case: <Description>' -ForEach @(
        @{ Description = 'behavioral cases alone'; WithFile = $false }
        @{ Description = 'behavioral cases and a file case'; WithFile = $true }
    ) {
        <#
            RuntimeVerified says the profile loads as it should: listed, without
            a warning, with a bounded tool set. Only a Runtime case, C1 or C2,
            shows that; a behavioral sample on one model does not, so it can
            never raise the claim alone, however many of its runs passed.
        #>
        $case = @(
            (script:New-CaseFixture -Id 'B1' -Kind 'Behavior' -Outcome 'Passed' -Runs 5 -PassedRuns 5)
            (script:New-CaseFixture -Id 'B2' -Kind 'Behavior' -Outcome 'Passed' -Runs 5 -PassedRuns 5)
        )

        if ($WithFile)
        {
            $case += script:New-CaseFixture -Id 'C3' -Kind 'File' -Outcome 'Passed'
        }

        $clientContract = script:New-ClientContractFixture -Case $case

        $result = InModuleScope CopilotAtelier -Parameters @{ ClientContract = $clientContract; Hash = $script:boundHash } {
            param ($ClientContract, $Hash)
            Resolve-CopilotAtelierClientVerification -ClientContract $ClientContract -Name 'fixture-agent' -ArtifactSha256 $Hash
        }

        $result.VerificationState | Should -BeExactly 'StructurallyChecked' -Because 'no case shows how the profile loads'
        $result.VerifiedRuntime | Should -BeNullOrEmpty
        @($result.VerifiedCase) | Should -Be @($case.Id) -Because 'the passed cases are still listed'
    }
}

Describe 'Get-CopilotAtelierClientAdapter' -Tag 'Unit' {
    It 'Should report only the agents that have been adapted so far' {
        $result = @(Get-CopilotAtelierClientAdapter -Client 'copilot-cli')

        $result.Name | Should -Be @('software-engineer', 'troubleshooter', 'software-architect')
        $result.IsAdapted | Should -BeTrue
    }

    It 'Should report both clients for the representative profile' {
        $result = @(Get-CopilotAtelierClientAdapter -Name 'software-engineer')

        @($result.Client) | Should -Be @('vscode', 'copilot-cli')
    }

    It 'Should keep the VS Code profile authoritative and unmodified' {
        $result = Get-CopilotAtelierClientAdapter -Name 'software-engineer' -Client 'vscode'

        $result.IsAuthoritativeSource | Should -BeTrue
        $result.UnsupportedCapability | Should -BeNullOrEmpty
        $result.Preamble | Should -BeNullOrEmpty -Because 'the authoritative profile is returned untouched'
        $result.Content |
            Should -BeExactly ([System.IO.File]::ReadAllText($result.SourcePath) -replace "`r`n", "`n")
    }

    It 'Should fall back to StructurallyChecked once the file no longer matches its runtime receipt' {
        <#
            A receipt is evidence about the bytes its cases ran on. An edited
            profile is another file, about which the receipt proves nothing, so
            the claim falls back on its own instead of waiting for someone to
            remember the receipt.
        #>
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $agentDirectory = Join-Path $root 'com.github.copilot/agents'
        New-Item -ItemType Directory -Path $agentDirectory -Force | Out-Null

        $shipped = (Get-CopilotAtelierClientAdapter -Name 'software-engineer' -Client 'vscode').SourcePath
        $edited = ([System.IO.File]::ReadAllText($shipped) -replace "`r`n", "`n") + "`nOne line added after the cases ran.`n"
        [System.IO.File]::WriteAllText((Join-Path $agentDirectory 'software-engineer.agent.md'), $edited, [System.Text.UTF8Encoding]::new($false))

        foreach ($result in @(Get-CopilotAtelierClientAdapter -Name 'software-engineer' -ContentPath $root))
        {
            $result.RuntimeReceiptStatus |
                Should -BeExactly 'Stale' -Because "$($result.Client) has a receipt for the shipped file, and this file is not that one"
            $result.VerificationState | Should -BeExactly 'StructurallyChecked' -Because $result.Client
            $result.VerifiedRuntime | Should -BeNullOrEmpty -Because $result.Client
            $result.VerifiedClientVersion | Should -BeNullOrEmpty -Because $result.Client
            $result.VerifiedCase | Should -BeNullOrEmpty -Because $result.Client
            $result.RuntimeReceipt | Should -BeNullOrEmpty -Because $result.Client
        }
    }

    It 'Should leave the Copilot CLI variant unchanged by a model bump, which retires only the VS Code receipt' {
        <#
            The Copilot CLI variant emits no model, so a model bump leaves the
            composed file as it was; only the profile VS Code loads changes.
            docs/client-adapter-evals.md says so, and this keeps it true. The
            variant's half needs no receipt, so it runs after a model bump too;
            each receipt's half runs while that receipt is bound.
        #>
        $shipped = @(Get-CopilotAtelierClientAdapter -Name 'software-engineer')
        $shippedVsCode = $shipped | Where-Object -Property Client -EQ -Value 'vscode'
        $shippedCli = $shipped | Where-Object -Property Client -EQ -Value 'copilot-cli'

        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $agentDirectory = Join-Path $root 'com.github.copilot/agents'
        New-Item -ItemType Directory -Path $agentDirectory -Force | Out-Null

        $text = [System.IO.File]::ReadAllText($shippedCli.SourcePath)
        $bumped = [regex]::new('(?m)^model:.*$').Replace($text, "model: ['Claude Opus 9 (copilot)', 'Claude Sonnet 9 (copilot)']", 1)
        $bumped | Should -Not -BeExactly $text -Because 'the copy differs from the shipped profile in its model line alone'
        [System.IO.File]::WriteAllText((Join-Path $agentDirectory 'software-engineer.agent.md'), $bumped, [System.Text.UTF8Encoding]::new($false))

        $vsCode = Get-CopilotAtelierClientAdapter -Name 'software-engineer' -Client 'vscode' -ContentPath $root
        $cli = Get-CopilotAtelierClientAdapter -Name 'software-engineer' -Client 'copilot-cli' -ContentPath $root

        $cli.ArtifactSha256 | Should -BeExactly $shippedCli.ArtifactSha256 -Because 'the composed variant emits no model'
        $vsCode.ArtifactSha256 | Should -Not -BeExactly $shippedVsCode.ArtifactSha256 -Because 'VS Code loads the profile itself, and the bump changed it'

        if ($shippedCli.RuntimeReceiptStatus -eq 'Bound')
        {
            $cli.RuntimeReceiptStatus | Should -BeExactly 'Bound' -Because 'a model bump leaves the Copilot CLI receipt bound'
        }

        if ($shippedVsCode.RuntimeReceiptStatus -eq 'Bound')
        {
            $vsCode.RuntimeReceiptStatus | Should -BeExactly 'Stale' -Because 'a model bump retires the VS Code receipt'
        }
    }

    It 'Should not bind the source profile receipt to a copy whose bytes differ only in line endings' {
        <#
            The receipt vouches for the bytes the runtime read. A CRLF copy reads
            the same once normalized, but it is not the file the cases ran on.
        #>
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $agentDirectory = Join-Path $root 'com.github.copilot/agents'
        New-Item -ItemType Directory -Path $agentDirectory -Force | Out-Null

        $shipped = (Get-CopilotAtelierClientAdapter -Name 'software-engineer' -Client 'vscode').SourcePath
        $crlf = [System.IO.File]::ReadAllText($shipped) -replace "`r`n", "`n" -replace "`n", "`r`n"
        [System.IO.File]::WriteAllText((Join-Path $agentDirectory 'software-engineer.agent.md'), $crlf, [System.Text.UTF8Encoding]::new($false))

        $result = Get-CopilotAtelierClientAdapter -Name 'software-engineer' -Client 'vscode' -ContentPath $root

        $result.RuntimeReceiptStatus | Should -BeExactly 'Stale'
        $result.VerificationState | Should -BeExactly 'StructurallyChecked'
    }

    It 'Should back every runtime claim about the shipped profile with a receipt bound to its exact bytes' {
        <#
            This holds whether the committed receipt is current or stale: a
            bound receipt licenses the claim, and anything else falls back. The
            authoritative profile is hashed as the file it is, and a composed
            variant as the UTF-8 bytes the build writes.
        #>
        foreach ($result in @(Get-CopilotAtelierClientAdapter -Name 'software-engineer'))
        {
            $byte = if ($result.IsAuthoritativeSource)
            {
                [System.IO.File]::ReadAllBytes($result.SourcePath)
            }
            else
            {
                [System.Text.UTF8Encoding]::new($false).GetBytes($result.Content)
            }

            $hashProvider = [System.Security.Cryptography.SHA256]::Create()

            try
            {
                $expectedHash = [System.BitConverter]::ToString($hashProvider.ComputeHash($byte)).Replace('-', '').ToLowerInvariant()
            }
            finally
            {
                $hashProvider.Dispose()
            }

            $result.ArtifactSha256 | Should -BeExactly $expectedHash -Because "$($result.Client) reports the hash of the file a client loads"

            if ($result.VerificationState -eq 'RuntimeVerified')
            {
                $result.RuntimeReceiptStatus | Should -BeExactly 'Bound' -Because $result.Client
                $result.RuntimeReceipt.ArtifactSha256 | Should -BeExactly $result.ArtifactSha256 -Because $result.Client
                $result.VerifiedClientVersion | Should -BeExactly $result.RuntimeReceipt.RuntimeVersion -Because $result.Client
                $result.VerifiedRuntime | Should -BeExactly $result.RuntimeReceipt.RuntimeId -Because "$($result.Client) names what ran"

                $passed = @($result.RuntimeReceipt.Case | Where-Object -FilterScript { $_.Outcome -ceq 'Passed' } | ForEach-Object -Process { $_.Id })
                $result.VerifiedCase | Should -Not -BeNullOrEmpty -Because $result.Client
                $result.VerifiedCase | Should -Be $passed -Because "$($result.Client) verifies exactly the cases its receipt records as passed"
                @($result.RuntimeReceipt.Case | Where-Object -FilterScript { $_.Outcome -cne 'Passed' }) |
                    Should -BeNullOrEmpty -Because "$($result.Client) claims a runtime result only while every case its receipt records passed"
            }
            else
            {
                $result.VerificationState | Should -BeExactly 'StructurallyChecked' -Because $result.Client
                $result.VerifiedRuntime | Should -BeNullOrEmpty -Because $result.Client
                $result.VerifiedClientVersion | Should -BeNullOrEmpty -Because $result.Client
            }
        }
    }

    It 'Should refuse an explicitly required workflow the client cannot run' {
        { Get-CopilotAtelierClientAdapter -Name 'software-engineer' -Client 'copilot-cli' -RequiredWorkflow 'cycle:full' } |
            Should -Throw -ExpectedMessage '*cycle:full*'
    }

    It 'Should refuse an explicitly required workflow the profile does not offer' {
        { Get-CopilotAtelierClientAdapter -Name 'software-engineer' -Client 'copilot-cli' -RequiredWorkflow 'no-such-mode' } |
            Should -Throw -ExpectedMessage '*no-such-mode*'
    }

    It 'Should refuse an agent that is outside the adapted rollout' {
        { Get-CopilotAtelierClientAdapter -Name 'technical-writer' -Client 'copilot-cli' } |
            Should -Throw -ExpectedMessage '*technical-writer*'
    }
}
