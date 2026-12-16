BeforeAll {
    $script:projectPath = Convert-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')
    . (Join-Path $script:projectPath 'tests/Helpers/DeploymentProfile.ps1')
    Import-CopilotAtelierTestModule -ProjectPath $script:projectPath
}

Describe 'The Copilot CLI home steps with a plan made before the home changed' -Tag 'Unit' {
    BeforeEach {
        $script:profile = New-CopilotAtelierTestProfile -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))) -ProjectPath $script:projectPath
        Copy-Item -LiteralPath (Join-Path $script:projectPath 'com.github.copilot/agents/software-engineer.agent.md') -Destination (Join-Path $script:profile.ContentPath 'com.github.copilot/agents')
        $null = Install-CopilotAtelier -ContentPath $script:profile.ContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment
        $script:cliHome = Join-Path $script:profile.HomePath '.copilot-atelier-cli'
        $script:cliVariant = Join-Path $script:cliHome 'agents/software-engineer.agent.md'
        $script:cliManifest = Join-Path $script:cliHome '.copilot-atelier-cli-home.json'
        $script:linkType = if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) { 'Junction' } else { 'SymbolicLink' }
    }

    AfterEach {
        Restore-CopilotAtelierTestProfile -Original $script:profile.Original
    }

    It 'Should keep a variant that <Case> after the plan, and say so' -ForEach @(
        @{ Case = 'appeared'; Removed = $true; Warning = '*appeared while this installation ran*' }
        @{ Case = 'changed'; Removed = $false; Warning = '*changed while this installation ran*' }
    ) {
        $recordedHash = (Get-FileHash -LiteralPath $script:cliVariant -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($Removed)
        {
            Remove-Item -LiteralPath $script:cliVariant -Force
        }

        $plan = InModuleScope CopilotAtelier -Parameters @{ HomePath = $script:cliHome; TargetPath = $script:profile.TargetPath } {
            param ($HomePath, $TargetPath)
            Get-CopilotAtelierCliHomePlan -Path $HomePath -TargetPath $TargetPath -Variant @([pscustomobject] @{ FileName = 'software-engineer.agent.md'; Content = "the next release's variant`n" })
        }
        @($plan.Variant)[0].Action | Should -Be 'Write' -Because 'the plan must still see a variant it may write'
        Set-Content -LiteralPath $script:cliVariant -Value 'written by someone else after the plan'

        $outcome = InModuleScope CopilotAtelier -Parameters @{ Plan = $plan; LinkType = $script:linkType } {
            param ($Plan, $LinkType)
            $result = Set-CopilotAtelierCliHome -Plan $Plan -LinkItemType $LinkType -Confirm:$false -WarningVariable homeWarning -WarningAction SilentlyContinue
            [pscustomobject] @{ Result = $result; Warning = @($homeWarning | ForEach-Object -Process { $_.Message }) }
        }

        Get-Content -LiteralPath $script:cliVariant -Raw | Should -Match 'written by someone else after the plan'
        $outcome.Result.PreservedFiles | Should -Contain 'agents/software-engineer.agent.md'
        $outcome.Warning -join "`n" | Should -BeLike $Warning
        $entry = @((Get-Content -LiteralPath $script:cliManifest -Raw | ConvertFrom-Json).files | Where-Object -Property path -EQ -Value 'agents/software-engineer.agent.md')
        if ($Removed)
        {
            $entry | Should -HaveCount 0 -Because 'a file this module did not write is never adopted'
        }
        else
        {
            $entry.sha256 | Should -Be $recordedHash -Because 'the bytes this module wrote stay recorded until a later run sees the edit'
        }
    }

    It 'Should keep a variant that changed during the removal, with the manifest' {
        $plan = InModuleScope CopilotAtelier -Parameters @{ HomePath = $script:cliHome; TargetPath = $script:profile.TargetPath } {
            param ($HomePath, $TargetPath)
            Get-CopilotAtelierCliHomeRemovalPlan -Path $HomePath -TargetPath $TargetPath
        }
        @($plan.Remove).RelativePath | Should -Contain 'agents/software-engineer.agent.md'
        Set-Content -LiteralPath $script:cliVariant -Value 'edited while the removal ran'

        $outcome = InModuleScope CopilotAtelier -Parameters @{ Plan = $plan } {
            param ($Plan)
            $result = Remove-CopilotAtelierCliHome -Plan $Plan -LinkComparer (Get-CopilotAtelierPathComparer -Path $Plan.TargetPath) -Confirm:$false -WarningVariable homeWarning -WarningAction SilentlyContinue
            [pscustomobject] @{ Result = $result; Warning = @($homeWarning | ForEach-Object -Process { $_.Message }) }
        }

        Get-Content -LiteralPath $script:cliVariant -Raw | Should -Match 'edited while the removal ran'
        $outcome.Result.PreservedFiles | Should -Contain 'agents/software-engineer.agent.md'
        $outcome.Result.ManifestKept | Should -BeTrue
        Test-Path -LiteralPath $script:cliManifest -PathType Leaf | Should -BeTrue
        $outcome.Warning -join "`n" | Should -BeLike '*changed during the removal*'
    }
}

Describe 'Resolve-CopilotAtelierLinkTarget' -Tag 'Unit' {
    It 'Should return nothing for a reparse point whose target PowerShell cannot read' {
        InModuleScope CopilotAtelier {
            Mock -CommandName Get-Item -MockWith {
                [pscustomobject] @{
                    Attributes = [System.IO.FileAttributes]::Directory -bor [System.IO.FileAttributes]::ReparsePoint
                    Target     = $null
                }
            }

            Resolve-CopilotAtelierLinkTarget -LinkPath (Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath 'copilot-atelier-cli-probe/skills')
        } | Should -BeNullOrEmpty
    }
}
