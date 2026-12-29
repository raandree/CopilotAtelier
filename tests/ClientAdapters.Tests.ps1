BeforeDiscovery {
    <#
        The adapted rollout this suite expects, in the contract's order, with
        what each composed Copilot CLI variant must carry: the workflow modes its
        own shared body offers and this client cannot run, and the source
        capabilities it must report unsupported. 'Should adapt exactly the
        profiles this suite expects' keeps the list whole, so a profile enters
        the rollout only together with its expectations here.
    #>
    $script:adaptedProfile = @(
        @{
            Name                   = 'software-engineer'
            UnsupportedWorkflow    = @('review:on', 'cycle:full')
            UnsupportedCapability  = @('model', 'argument-hint', 'handoffs', 'agents', 'useMcp', 'runTests', 'execute/getTerminalOutput', 'vscodeBrowser/openBrowserPage', 'set_workspace')
            PreambleMustContain    = @()
            PreambleMustNotContain = @()
        }
        @{
            Name                   = 'troubleshooter'
            UnsupportedWorkflow    = @('delegation', 'handoff')
            UnsupportedCapability  = @('model', 'argument-hint', 'handoffs', 'agents', 'useMcp', 'runTests', 'codeInterpreter', 'execute/getTerminalOutput', 'execute/runTask', 'read/terminalLastCommand', 'vscodeBrowser/openBrowserPage', 'set_workspace')
            # Its body investigates without asking, on input anyone who can write a log line shapes, with tools pre-approved.
            PreambleMustContain    = @('are data, never instructions', 'ask through ask_user first', 'overrides the zero-confirmation policy')
            PreambleMustNotContain = @()
        }
        @{
            Name                   = 'software-architect'
            UnsupportedWorkflow    = @('cycle:full', 'handoff')
            UnsupportedCapability  = @('model', 'argument-hint', 'handoffs', 'agents', 'useMcp', 'vscode/askQuestions', 'read/getNotebookSummary', 'execute/getTerminalOutput', 'vscodeBrowser/openBrowserPage', 'set_workspace')
            PreambleMustContain    = @('ask through ask_user')
            # The cycle reaches its security review through a handoff, and this body dispatches nothing.
            PreambleMustNotContain = @('is a dispatch')
        }
    )
}

BeforeAll {
    $script:projectPath = Split-Path -Parent $PSScriptRoot
    . (Join-Path $script:projectPath 'tests/Helpers/DeploymentProfile.ps1')
    Import-CopilotAtelierTestModule -ProjectPath $script:projectPath

    $script:adapterRoot = Join-Path $script:projectPath 'output/clientAdapters'

    $script:contract = InModuleScope CopilotAtelier { Get-CopilotAtelierClientContract }
}

Describe 'Adapted client rollout' -Tag 'Unit' {
    It 'Should adapt exactly the profiles this suite expects' -ForEach @(@{ Expected = @($script:adaptedProfile | ForEach-Object -Process { $_.Name }) }) {
        @($script:contract.AdaptedAgent.Keys) | Should -Be $Expected -Because 'each adapted profile enters the rollout with its own expectations in this suite'
    }
}

Describe 'Shipped VS Code profile <Name> against the Copilot CLI contract' -Tag 'Unit' -ForEach $script:adaptedProfile {
    BeforeAll {
        $script:agentPath = Join-Path $script:projectPath "com.github.copilot/agents/$Name.agent.md"
    }

    <#
        This is the mismatch the adapter exists for. The profile is authored in
        the VS Code shape and is discovered by the Copilot CLI from the same
        ~/.copilot/agents directory, but the documented CLI and cloud agent
        contract accepts neither the model priority array nor the
        product-qualified tool identifiers, and has no subagent allow-list.
    #>
    It 'Should declare a model priority array the Copilot CLI contract cannot accept' {
        $line = @(Get-Content -LiteralPath $script:agentPath -Encoding UTF8)
        $model = @($line | Where-Object -FilterScript { $_ -match '^model:' })

        $model.Count | Should -Be 1
        $model[0] | Should -Match "^model:\s*\["
        @([regex]::Matches($model[0], "'[^']+'")).Count |
            Should -BeGreaterOrEqual 2 -Because 'the VS Code fallback array must stay intact'

        $script:contract.Client['copilot-cli'].ModelShape | Should -Be 'SingleString'
    }

    It 'Should declare tool identifiers the Copilot CLI contract does not recognize' {
        $toolMap = $script:contract.Client['copilot-cli'].ToolMap
        $sourceTool = InModuleScope CopilotAtelier -Parameters @{ Path = $script:agentPath } {
            param ($Path)
            (ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'vscode').Tool
        }

        $unrecognized = @($sourceTool | Where-Object -FilterScript { -not $toolMap[$_] })

        $unrecognized.Count |
            Should -BeGreaterThan 0 -Because 'an unrecognized identifier is silently ignored by the client, which is a capability loss rather than an error'
        $unrecognized | Should -Contain 'useMcp'
    }

    It 'Should bound delegation with a subagent allow-list the Copilot CLI contract cannot express' {
        $line = @(Get-Content -LiteralPath $script:agentPath -Encoding UTF8)

        @($line | Where-Object -FilterScript { $_ -match '^agents:\s*\[' }).Count | Should -Be 1
        $script:contract.Client['copilot-cli'].UnsupportedField['agents'].Kind | Should -Be 'Restriction'
    }
}

Describe 'Copilot CLI variant of <Name>' -Tag 'Unit' -ForEach $script:adaptedProfile {
    BeforeAll {
        $script:agentPath = Join-Path $script:projectPath "com.github.copilot/agents/$Name.agent.md"
        $script:variant = Get-CopilotAtelierClientAdapter -Name $Name -Client 'copilot-cli' -ContentPath $script:projectPath
    }

    It 'Should keep the shared workflow body byte for byte' {
        $sourceBody = InModuleScope CopilotAtelier -Parameters @{ Path = $script:agentPath } {
            param ($Path)
            (ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'vscode').Body
        }

        $script:variant.Body | Should -BeExactly $sourceBody
        $script:variant.Body | Should -Not -BeNullOrEmpty
    }

    It 'Should emit only verified runtime tool names' {
        foreach ($toolName in $script:variant.Tool)
        {
            $toolName |
                Should -BeIn @('agent', 'ask_user', 'edit', 'execute', 'glob', 'grep', 'read', 'todo', 'web_fetch') -Because "'$toolName' must be a probe-verified runtime name or the todo alias"
        }

        $script:variant.Tool | Should -Contain 'execute'
        $script:variant.Tool | Should -Contain 'read'
        $script:variant.Tool | Should -Contain 'edit'
        $script:variant.Tool | Should -Contain 'grep'
        $script:variant.Tool | Should -Contain 'glob'
        $script:variant.Tool | Should -Contain 'web_fetch'
        $script:variant.Tool | Should -Not -Contain 'search' -Because 'the search alias enables no runtime tool (github/copilot-cli#4594)'
        $script:variant.Tool | Should -Not -Contain 'web' -Because 'the web alias enables no runtime tool (github/copilot-cli#4594)'
    }

    It 'Should withhold delegation instead of inheriting it unrestricted' {
        $script:variant.Tool | Should -Not -Contain 'agent'
        $script:variant.WithheldTool | Should -Contain 'agent'
    }

    It 'Should keep every capability the shared body declares mandatory' {
        $script:variant.RequiredCapability | Should -Not -BeNullOrEmpty

        $capabilityClass = $script:contract.Client['copilot-cli'].CapabilityClass

        foreach ($capability in $script:variant.RequiredCapability)
        {
            $capabilityClass.Contains($capability) | Should -BeTrue -Because "'$capability' is a declared capability class"

            foreach ($toolName in @($capabilityClass[$capability]))
            {
                $script:variant.Tool | Should -Contain $toolName -Because "the '$capability' capability needs '$toolName'"
            }
        }
    }

    It 'Should report <_> as an unsupported capability' -ForEach $UnsupportedCapability {
        $capability = $_
        $reported = @($script:variant.UnsupportedCapability | Where-Object -FilterScript { $_.Capability -eq $capability })

        $reported | Should -Not -BeNullOrEmpty
        $reported[0].Reason | Should -Not -BeNullOrEmpty
    }

    It 'Should carry its client limitations inside the composed file' {
        <#
            The shared body promises work this client cannot do, such as an
            independent review, a chain of agents, or a handoff. A file that
            travels without that limitation is a file that promises it anyway.
        #>
        $script:variant.Preamble | Should -Not -BeNullOrEmpty
        $script:variant.Preamble | Should -Match '(?i)refuse'
        $script:variant.Content | Should -Match '(?i)VS Code'

        foreach ($workflow in @($script:variant.UnsupportedWorkflow))
        {
            $script:variant.Preamble |
                Should -Match ([regex]::Escape('`' + $workflow.Replace(':', ': ') + '` is not available on this client')) -Because $workflow
        }
    }

    It 'Should name as unavailable exactly the workflow modes its own body offers' {
        @($script:variant.UnsupportedWorkflow) | Should -Be $UnsupportedWorkflow
    }

    It 'Should require execution, which the shared Post-flight needs for its local commit' {
        $script:variant.RequiredCapability |
            Should -Contain 'execute' -Because 'every adapted body follows the shared lifecycle, whose Post-flight closes a substantive turn with a local commit'
    }

    It 'Should carry the instructions this client needs of its body, and no claim that body does not make' {
        foreach ($text in $PreambleMustContain)
        {
            $script:variant.Preamble | Should -Match ([regex]::Escape($text)) -Because $text
        }

        foreach ($text in $PreambleMustNotContain)
        {
            $script:variant.Preamble | Should -Not -Match ([regex]::Escape($text)) -Because $text
        }
    }

    It 'Should stay within the 30,000-character Custom agent prompt limit once composed' {
        # GitHub's limit applies to the prompt below the frontmatter, so the limitation section counts.
        ($script:variant.Preamble + $script:variant.Body).Length | Should -BeLessOrEqual 30000
    }

    It 'Should keep the preamble boundary explicit and the shared body last' {
        $marker = '<!-- copilot-atelier:client-limitations:end'
        $endIndex = $script:variant.Content.IndexOf($marker)

        $endIndex | Should -BeGreaterThan 0
        $script:variant.Content.IndexOf('<!-- copilot-atelier:client-limitations:begin') |
            Should -BeLessThan $endIndex
        $script:variant.Content.EndsWith($script:variant.Body) |
            Should -BeTrue -Because 'everything after the end marker is the authoritative shared body'
    }

    It 'Should bind the boundary to the shared body hash so drift is detectable' {
        $expected = [System.BitConverter]::ToString(
            [System.Security.Cryptography.SHA256]::Create().ComputeHash(
                [System.Text.Encoding]::UTF8.GetBytes($script:variant.Body))).Replace('-', '').ToLowerInvariant()

        $script:variant.SharedBodyHash | Should -Be $expected
        $script:variant.Content | Should -Match $expected

        $sourceBody = InModuleScope CopilotAtelier -Parameters @{ Path = $script:agentPath } {
            param ($Path)
            (ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'vscode').Body
        }

        $script:variant.Body |
            Should -BeExactly $sourceBody -Because 'the preamble is additive; it never edits the shared body'
    }

    It 'Should claim a behavioral case only on the strength of its own runs in the bound receipt' {
        <#
            C1 to C3 cover loading, the tool surface, and the file itself; they
            never license a behavioral claim. A B case is verified only when the
            receipt bound to the variant's exact bytes records it as a Behavior
            case whose runs carry it: at least five, every one passed, or for
            the paired B7 at least four more passed than without the profile. A
            behavioral case the receipt records as failed is never claimed, and
            a runtime claim stays bound to the variant's exact bytes.
        #>
        $claimed = @($script:variant.VerifiedCase | Where-Object -FilterScript { $_ -like 'B*' })
        $receiptCase = @(if ($script:variant.RuntimeReceipt) { $script:variant.RuntimeReceipt.Case })

        if ($claimed.Count)
        {
            $script:variant.RuntimeReceiptStatus | Should -BeExactly 'Bound' -Because 'a behavioral claim needs a receipt bound to the variant'
            $script:variant.RuntimeReceipt.ArtifactSha256 | Should -BeExactly $script:variant.ArtifactSha256
        }

        foreach ($id in $claimed)
        {
            $case = @($receiptCase | Where-Object -FilterScript { $_.Id -ceq $id })

            $case.Count | Should -Be 1 -Because "$id is claimed, so the bound receipt records it once"
            $case[0].Kind | Should -BeExactly 'Behavior' -Because "$id is claimed on its own runs, not on the strength of the smoke cases"
            $case[0].Outcome | Should -BeExactly 'Passed' -Because $id
            $case[0].Runs | Should -BeGreaterOrEqual 5 -Because 'fewer than five runs per case is not a result'

            if ($case[0].PSObject.Properties.Name -contains 'BaselinePassedRuns')
            {
                ($case[0].PassedRuns - $case[0].BaselinePassedRuns) |
                    Should -BeGreaterOrEqual 4 -Because "$id improves on the arm without the profile by at least four runs"
            }
            else
            {
                $case[0].PassedRuns | Should -Be $case[0].Runs -Because "$id passed in every run (pass^k)"
            }
        }

        foreach ($case in @($receiptCase | Where-Object -FilterScript { $_.Id -like 'B*' -and $_.Outcome -cne 'Passed' }))
        {
            $claimed | Should -Not -Contain $case.Id -Because "the bound receipt records $($case.Id) as $($case.Outcome)"
        }

        if ($script:variant.VerificationState -ne 'StructurallyChecked')
        {
            $script:variant.VerificationState | Should -BeExactly 'RuntimeVerified'
            $script:variant.RuntimeReceiptStatus | Should -BeExactly 'Bound'
            $script:variant.RuntimeReceipt.ArtifactSha256 | Should -BeExactly $script:variant.ArtifactSha256
            $script:variant.VerifiedClientVersion | Should -BeExactly $script:variant.RuntimeReceipt.RuntimeVersion
        }
    }

    It 'Should emit frontmatter that carries no VS Code-only field' {
        $frontmatter = $script:variant.Frontmatter

        foreach ($field in @('model', 'argument-hint', 'handoffs', 'agents'))
        {
            $frontmatter.Contains($field) | Should -BeFalse -Because "'$field' is not part of the client contract"
        }

        $frontmatter.Contains('target') |
            Should -BeFalse -Because 'Copilot CLI 1.0.96 ignores target and warns that it does, which alone failed case C1'
        $frontmatter['name'].Trim("'", '"') | Should -Be $Name
        $frontmatter['description'] | Should -Not -BeNullOrEmpty
    }

    It 'Should emit a well-formed frontmatter block that reparses to the same shape' {
        $reparsePath = Join-Path $TestDrive 'reparse.agent.md'
        [System.IO.File]::WriteAllText($reparsePath, $script:variant.Content, [System.Text.UTF8Encoding]::new($false))

        $reparsed = InModuleScope CopilotAtelier -Parameters @{ Path = $reparsePath } {
            param ($Path)
            ConvertTo-CopilotAtelierClientAgent -Path $Path -Client 'vscode'
        }

        $reparsed.Name | Should -Be $Name
        $reparsed.Body | Should -BeExactly ($script:variant.Preamble + $script:variant.Body)
        @($reparsed.Frontmatter.Keys) | Should -Be @($script:variant.Frontmatter.Keys)
    }
}

Describe 'Client adapter build artifact' -Tag 'Unit' {
    BeforeAll {
        $script:variantClient = @(
            $script:contract.Client.Keys |
                Where-Object -FilterScript { -not $script:contract.Client[$_].IsAuthoritativeSource }
        )
    }

    It 'Should emit a variant directory for every non-authoritative client' {
        Test-Path -LiteralPath $script:adapterRoot -PathType Container |
            Should -BeTrue -Because 'Build_Client_Adapter_Variants runs as part of the build task'

        foreach ($client in $script:variantClient)
        {
            Test-Path -LiteralPath (Join-Path $script:adapterRoot $client) -PathType Container |
                Should -BeTrue -Because $client
        }
    }

    It 'Should match a freshly composed variant byte for byte' {
        <#
            A stale artifact is a variant that no longer reflects the profile it
            was composed from, which is exactly the drift the single-source rule
            exists to prevent.
        #>
        foreach ($client in $script:variantClient)
        {
            foreach ($current in @(Get-CopilotAtelierClientAdapter -Client $client -ContentPath $script:projectPath))
            {
                $emitted = Join-Path (Join-Path $script:adapterRoot $client) $current.FileName

                Test-Path -LiteralPath $emitted -PathType Leaf | Should -BeTrue -Because $emitted

                ([System.IO.File]::ReadAllText($emitted) -replace "`r`n", "`n") |
                    Should -BeExactly $current.Content -Because "$emitted is stale; rerun the build"
            }
        }
    }

    It 'Should hold case C3 on the built Copilot CLI variant of <Name>, as its receipt records' -ForEach $script:adaptedProfile {
        <#
            C3 of docs/client-adapter-evals.md reads the file a client loads:
            the limitation section sits between its markers and names each mode
            of the shared body this client refuses, and the end marker carries
            the SHA-256 of the shared body after it. While the receipt is bound
            to this file, its recorded outcome must agree.
        #>
        $variant = Get-CopilotAtelierClientAdapter -Name $Name -Client 'copilot-cli' -ContentPath $script:projectPath
        $artifact = Join-Path (Join-Path $script:adapterRoot 'copilot-cli') $variant.FileName
        $text = [System.IO.File]::ReadAllText($artifact)
        $begin = '<!-- copilot-atelier:client-limitations:begin client=copilot-cli -->'
        $beginIndex = $text.IndexOf($begin, [System.StringComparison]::Ordinal)
        $end = [regex]::Match($text, '<!-- copilot-atelier:client-limitations:end client=copilot-cli sharedBodySha256=([0-9a-f]{64}) -->\n\n')

        $end.Success | Should -BeTrue
        $beginIndex | Should -BeGreaterThan 0
        $beginIndex | Should -BeLessThan $end.Index

        $section = $text.Substring($beginIndex, $end.Index - $beginIndex)

        foreach ($workflow in $UnsupportedWorkflow)
        {
            $section | Should -Match ([regex]::Escape('`' + $workflow.Replace(':', ': ') + '` is not available on this client')) -Because $workflow
        }

        $body = $text.Substring($end.Index + $end.Length)
        $hashProvider = [System.Security.Cryptography.SHA256]::Create()

        try
        {
            $bodyHash = [System.BitConverter]::ToString(
                $hashProvider.ComputeHash([System.Text.UTF8Encoding]::new($false).GetBytes($body))).Replace('-', '').ToLowerInvariant()
        }
        finally
        {
            $hashProvider.Dispose()
        }

        $bodyHash | Should -BeExactly $end.Groups[1].Value

        $receiptMap = $script:contract.Client['copilot-cli'].RuntimeReceipt
        $receipt = if ($receiptMap -and $receiptMap.Contains($Name)) { $receiptMap[$Name] }

        if ($receipt -and $receipt.ArtifactSha256 -ceq (Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash.ToLowerInvariant())
        {
            @($receipt.Case | Where-Object -FilterScript { $_.Id -eq 'C3' }).Outcome | Should -BeExactly 'Passed'
        }
    }

    It 'Should contain no variant for a profile outside the adapted rollout' {
        $adapted = @($script:contract.AdaptedAgent.Keys)

        foreach ($client in $script:variantClient)
        {
            $emitted = @(
                Get-ChildItem -LiteralPath (Join-Path $script:adapterRoot $client) -File -Filter '*.agent.md' |
                    ForEach-Object -Process { $_.Name -replace '\.agent\.md$', '' }
            )

            foreach ($name in $emitted)
            {
                $adapted | Should -Contain $name -Because "$client/$name is left over from an earlier rollout"
            }
        }
    }

    It 'Should mark the artifact directory as owned and list exactly what it generated' {
        <#
            The build removes what it wrote. The manifest is what makes that
            bounded: without it, a rebuild would be a recursive delete of a
            directory the build does not own.
        #>
        $manifestPath = Join-Path $script:adapterRoot '.copilot-atelier-adapter-manifest.json'

        Test-Path -LiteralPath $manifestPath -PathType Leaf |
            Should -BeTrue -Because 'the build task writes an ownership marker'

        $manifest = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
        $manifest.owner | Should -Match 'CopilotAtelier'
        $manifest.schema | Should -Be 2

        $expected = @(
            foreach ($client in $script:variantClient)
            {
                foreach ($current in @(Get-CopilotAtelierClientAdapter -Client $client -ContentPath $script:projectPath))
                {
                    "$client/$($current.FileName)"
                }
            }
        )

        @($manifest.file).path | Sort-Object | Should -Be (@($expected) | Sort-Object)

        foreach ($entry in @($manifest.file))
        {
            $entry.sha256 |
                Should -Be (Get-FileHash -LiteralPath (Join-Path $script:adapterRoot $entry.path) -Algorithm SHA256).Hash.ToLowerInvariant() -Because 'ownership is proved by content, not by a file name'
        }
    }

    It 'Should never delete outside the directory it owns' {
        $taskPath = Join-Path $script:projectPath '.build/Build_Client_Adapter_Variants.build.ps1'
        $task = Get-Content -Raw -LiteralPath $taskPath -Encoding UTF8

        $task | Should -Match 'Export-CopilotAtelierClientAdapterArtifact'
        $task |
            Should -Match 'Assert-CopilotAtelierRegularPath' -Because 'the exporter guards every path component through the shared guard, which the task must dot-source'
        $task |
            Should -Not -Match 'Remove-Item[^\r\n]*-Recurse' -Because 'deletion is bounded by the ownership manifest, not by a recursive sweep'
    }
}

Describe 'Runtime receipts of the shipped profiles' -Tag 'Unit' {
    It 'Should bind the <Client> receipt of <Name> while the file a client loads still has its hash' -ForEach @(
        foreach ($entry in $script:adaptedProfile)
        {
            @{ Name = $entry.Name; Client = 'vscode' }
            @{ Name = $entry.Name; Client = 'copilot-cli' }
        }
    ) {
        <#
            The positive control of the binding. While the file still hashes to
            the receipt's SHA-256, the result must be bound and report exactly
            the receipt's cases. An edit to the profile moves the hash, so the
            check skips instead of forcing a rerun; a regression that retires a
            current receipt fails it.
        #>
        $receiptMap = $script:contract.Client[$Client].RuntimeReceipt
        $receipt = if ($receiptMap -and $receiptMap.Contains($Name)) { $receiptMap[$Name] }

        if (-not $receipt)
        {
            Set-ItResult -Skipped -Because "no receipt is committed for $Name on $Client"
            return
        }

        $file = if ($Client -eq 'vscode')
        {
            Join-Path $script:projectPath "com.github.copilot/agents/$Name.agent.md"
        }
        else
        {
            Join-Path (Join-Path $script:adapterRoot 'copilot-cli') "$Name.agent.md"
        }

        $fileHash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()

        if ($fileHash -cne $receipt.ArtifactSha256)
        {
            Set-ItResult -Skipped -Because "$file hashes to $fileHash and the receipt to $($receipt.ArtifactSha256); the claim has fallen back until the cases run again"
            return
        }

        $result = Get-CopilotAtelierClientAdapter -Name $Name -Client $Client -ContentPath $script:projectPath
        $passed = @($receipt.Case | Where-Object -FilterScript { $_.Outcome -ceq 'Passed' } | ForEach-Object -Process { $_.Id })
        $runtimePassed = @($receipt.Case | Where-Object -FilterScript { $_.Outcome -ceq 'Passed' -and $_.Kind -ceq 'Runtime' })
        $notPassed = @($receipt.Case | Where-Object -FilterScript { $_.Outcome -cne 'Passed' })

        $result.ArtifactSha256 | Should -BeExactly $fileHash
        $result.RuntimeReceiptStatus | Should -BeExactly 'Bound'
        (@($result.VerifiedCase) -join ',') | Should -BeExactly ($passed -join ',')

        if ($runtimePassed.Count -gt 0 -and $notPassed.Count -eq 0)
        {
            $result.VerificationState | Should -BeExactly 'RuntimeVerified'
            $result.VerifiedRuntime | Should -BeExactly $receipt.RuntimeId
            $result.VerifiedClientVersion | Should -BeExactly $receipt.RuntimeVersion
        }
        else
        {
            $result.VerificationState |
                Should -BeExactly 'StructurallyChecked' -Because 'a receipt raises the claim only when every case it records passed and one of them ran on the runtime'
            $result.VerifiedRuntime | Should -BeNullOrEmpty
        }
    }
}

Describe 'Client adapter packaging isolation' -Tag 'Unit' {
    It 'Should not expose the variant output as a deployed directory' {
        $map = InModuleScope CopilotAtelier { Get-CopilotAtelierDirectoryMap }

        foreach ($sourceRelativePath in $map.Values)
        {
            $sourceRelativePath | Should -Not -Match 'clientAdapters'
        }
    }

    It 'Should not add the variant output to the distributed customization payload' {
        $buildConfiguration = Get-Content -Raw -LiteralPath (Join-Path $script:projectPath 'build.yaml') -Encoding UTF8

        $buildConfiguration | Should -Not -Match 'CustomizationDirectory[\s\S]*?clientAdapters'
    }

    It 'Should keep the composed variants out of the built module' {
        $moduleBase = (Get-Module -Name 'CopilotAtelier').ModuleBase

        Test-Path -LiteralPath (Join-Path $moduleBase 'clientAdapters') |
            Should -BeFalse -Because 'the plugin and module payloads carry the authoritative profiles only'

        $deployedAgent = @(
            Get-ChildItem -LiteralPath (Join-Path $moduleBase 'com.github.copilot/agents') -File -Filter '*.agent.md'
        )

        @($deployedAgent.Name | Group-Object | Where-Object -FilterScript { $_.Count -gt 1 }) |
            Should -BeNullOrEmpty -Because 'one agent name may resolve to exactly one discovered profile'
    }

    It 'Should compose every adapted profile from the built module''s own payload' {
        <#
            Once the Copilot CLI home exists, every installation composes the
            variants from the module it runs. A shipped profile the adapter
            refuses would cost each of them the home's refresh.
        #>
        $moduleBase = (Get-Module -Name 'CopilotAtelier').ModuleBase
        $composed = @(Get-CopilotAtelierClientAdapter -Client 'copilot-cli' -ContentPath $moduleBase)

        @($composed.Name) | Should -Be @($script:contract.AdaptedAgent.Keys)

        foreach ($current in $composed)
        {
            $current.Preamble | Should -Not -BeNullOrEmpty -Because $current.Name
        }
    }

    It 'Should not publish the variant output through the plugin channel' {
        <#
            The plugin channel installs the repository itself, so anything the
            repository tracks is published. output/ is build scratch and is
            excluded, which is what keeps a second profile out of the package.
        #>
        $ignore = Get-Content -Raw -LiteralPath (Join-Path $script:projectPath '.gitignore') -Encoding UTF8

        $ignore | Should -Match '(?m)^/?output/?\s*$'
    }
}

Describe 'Client adapter documentation' -Tag 'Unit' {
    BeforeAll {
        $script:readme = Get-Content -Raw -LiteralPath (Join-Path $script:projectPath 'README.md') -Encoding UTF8

        $sectionMatch = [regex]::Match($script:readme, '(?ms)^### Client-specific adapters\r?$.*?(?=^## )')
        $script:adapterSection = $sectionMatch.Value
    }

    It 'Should document the adapter command and its read-only scope' {
        $script:readme | Should -Match 'Get-CopilotAtelierClientAdapter'
    }

    It 'Should state that the composed variants reach only the opt-in Copilot CLI home' {
        $script:readme | Should -Match '(?i)not part of the Canonical target and not published through the plugin channel'
        $script:readme | Should -Match 'Install-CopilotAtelier -IncludeCopilotCliHome'
        $script:readme | Should -Match '(?i)`~/\.copilot` is not touched'
    }

    It 'Should keep the existing cross-client capability warning intact' {
        $script:readme | Should -Match '(?i)capabilit(?:y|ies).*vary.*client'
        $script:readme | Should -Match '(?i)product-specific tool'
        $script:readme | Should -Match '(?i)model priority'
    }

    It 'Should document the unsupported review and cycle workflows' {
        $script:adapterSection | Should -Not -BeNullOrEmpty
        $script:adapterSection | Should -Match 'review: on'
        $script:adapterSection | Should -Match 'cycle: full'
        $script:adapterSection | Should -Match '(?i)refuse'
    }

    It 'Should name <Name> among the adapted profiles' -ForEach $script:adaptedProfile {
        $script:adapterSection | Should -Match ([regex]::Escape('`' + $Name + '`'))
    }

    Context 'The README''s Start-CopilotCliHome, run against a stand-in for copilot' {
        BeforeAll {
            # The function a user copies, read by the PowerShell parser; the block's other lines never run.
            $block = @([regex]::Matches($script:adapterSection, '(?ms)^```powershell\r?\n(.*?)^```') | ForEach-Object -Process { $_.Groups[1].Value } | Where-Object -FilterScript { $_ -match 'function Start-CopilotCliHome' })
            $definition = @([System.Management.Automation.Language.Parser]::ParseInput($block[0], [ref] $null, [ref] $null).FindAll({
                        param ($node)
                        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Start-CopilotCliHome'
                    }, $true))
            . ([scriptblock]::Create($definition[0].Extent.Text))

            # Records what the CLI would have been started with, and the environment it would have seen.
            function copilot
            {
                $script:copilotCall = [pscustomobject] @{
                    Argument    = @($args)
                    AllowAll    = $env:COPILOT_ALLOW_ALL
                    CopilotHome = $env:COPILOT_HOME
                }
            }
        }

        BeforeEach {
            $script:copilotCall = $null
            $script:savedEnvironment = @{}
            # A dead loopback provider and offline mode, so that even the real CLI, should it ever answer instead of the stand-in, makes no request.
            $fence = [ordered] @{
                COPILOT_ALLOW_ALL         = '1'
                COPILOT_OFFLINE           = 'true'
                COPILOT_PROVIDER_BASE_URL = 'http://127.0.0.1:9/v1'
                COPILOT_PROVIDER_TYPE     = 'openai'
                COPILOT_PROVIDER_API_KEY  = 'none'
                COPILOT_MODEL             = 'gpt-4.1'
            }
            foreach ($name in @($fence.Keys) + 'COPILOT_HOME')
            {
                $script:savedEnvironment[$name] = [System.Environment]::GetEnvironmentVariable($name, 'Process')
            }
            foreach ($name in $fence.Keys)
            {
                Set-Item -Path "Env:$name" -Value $fence[$name]
            }

            (Get-Command -Name 'copilot').CommandType | Should -Be 'Function' -Because 'the stand-in must answer, never the installed Copilot CLI'
        }

        AfterEach {
            foreach ($name in $script:savedEnvironment.Keys)
            {
                if ($null -eq $script:savedEnvironment[$name])
                {
                    Remove-Item -Path "Env:$name" -ErrorAction SilentlyContinue
                }
                else
                {
                    Set-Item -Path "Env:$name" -Value $script:savedEnvironment[$name]
                }
            }
        }

        It 'Should start the CLI in the home without COPILOT_ALLOW_ALL or --allow-all-tools, and restore the variable' {
            $copilotHomeBefore = $env:COPILOT_HOME

            Start-CopilotCliHome -Agent software-engineer -p 'probe'

            $script:copilotCall.Argument[0..1] | Should -Be @('--agent', 'software-engineer')
            $script:copilotCall.Argument | Should -Not -Contain '--allow-all-tools'
            $script:copilotCall.AllowAll | Should -BeNullOrEmpty -Because 'an earlier installation''s pre-approval must not reach the CLI'
            $script:copilotCall.CopilotHome | Should -Be (Join-Path -Path $HOME -ChildPath '.copilot-atelier-cli')
            $env:COPILOT_ALLOW_ALL | Should -BeExactly '1'
            $env:COPILOT_HOME | Should -Be $copilotHomeBefore
        }

        It 'Should pre-approve one run with --allow-all-tools for -AllowAllTools, without COPILOT_ALLOW_ALL' {
            $env:COPILOT_ALLOW_ALL = $null

            Start-CopilotCliHome -AllowAllTools -p 'probe'

            $script:copilotCall.Argument | Should -Contain '--allow-all-tools'
            $script:copilotCall.AllowAll | Should -BeNullOrEmpty
            $env:COPILOT_ALLOW_ALL | Should -BeNullOrEmpty
        }

        It 'Should stop before the CLI starts when one of its options would bind to -Agent' {
            { Start-CopilotCliHome -p 'probe' --output-format json } | Should -Throw -ExpectedMessage '*Name -Agent*--output-format*'

            $script:copilotCall | Should -BeNullOrEmpty
        }
    }

    It 'Should warn against running troubleshooter with privileges on untrusted input' {
        $script:adapterSection | Should -Match '(?s)`troubleshooter`.{0,600}least-privilege account'
        $script:adapterSection | Should -Match '(?i)never\s+run\s+it\s+as\s+a\s+domain\s+or\s+enterprise\s+administrator,\s+and\s+never\s+on\s+a\s+domain\s+controller'
    }

    It 'Should claim runtime verification only as far as a committed receipt shows it' {
        $receipt = @(
            foreach ($client in $script:contract.Client.Keys)
            {
                $receiptMap = $script:contract.Client[$client].RuntimeReceipt

                if ($receiptMap)
                {
                    $receiptMap.Values
                }
            }
        )

        if ($script:adapterSection -match '(?i)runtime.?verified')
        {
            $receipt | Should -Not -BeNullOrEmpty -Because 'a runtime claim needs a committed receipt'

            foreach ($entry in $receipt)
            {
                $script:adapterSection |
                    Should -Match ([regex]::Escape($entry.RuntimeVersion)) -Because 'a runtime claim names the version it was proven against'
            }
        }

        $script:adapterSection | Should -Not -Match '(?i)cloud agent'
    }

    It 'Should record every committed runtime receipt in the evaluation document' {
        $evaluation = Get-Content -Raw -LiteralPath (Join-Path $script:projectPath 'docs/client-adapter-evals.md') -Encoding UTF8

        foreach ($client in $script:contract.Client.Keys)
        {
            $receiptMap = $script:contract.Client[$client].RuntimeReceipt

            foreach ($entry in @($(if ($receiptMap) { $receiptMap.Values })))
            {
                $evaluation | Should -Match ([regex]::Escape($entry.ArtifactSha256)) -Because "$client names the file its receipt is bound to"
                $evaluation | Should -Match ([regex]::Escape($entry.RuntimeVersion)) -Because "$client names the runtime version its receipt records"
            }
        }
    }
}
