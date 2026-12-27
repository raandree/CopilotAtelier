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

    It 'Should keep a link the user made after the plan, where the plan <Case>, and say so' -ForEach @(
        @{ Case = 'created one'; Retarget = $false }
        @{ Case = 're-pointed one'; Retarget = $true }
    ) {
        $skillsLink = Join-Path $script:cliHome 'skills'
        $ownSkills = New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))) -Force
        $targetPath = $script:profile.TargetPath
        if ($Retarget)
        {
            # A second Canonical target, so the plan re-points the links that reach the first one.
            $targetPath = Join-Path $script:profile.HomePath 'SecondTarget'
            foreach ($name in @('instructions', 'hooks', 'skills'))
            {
                New-Item -ItemType Directory -Path (Join-Path $targetPath $name) -Force | Out-Null
            }
        }
        else
        {
            [System.IO.Directory]::Delete($skillsLink, $false)
        }

        $variant = @(Get-CopilotAtelierClientAdapter -Client 'copilot-cli' -ContentPath $script:profile.ContentPath)
        $plan = InModuleScope CopilotAtelier -Parameters @{ HomePath = $script:cliHome; TargetPath = $targetPath; Variant = $variant; Retarget = $Retarget } {
            param ($HomePath, $TargetPath, $Variant, $Retarget)
            Get-CopilotAtelierCliHomePlan -Path $HomePath -TargetPath $TargetPath -Variant $Variant -Retarget:$Retarget
        }
        @($plan.Link | Where-Object -Property Name -EQ -Value 'skills').Action | Should -Be $(if ($Retarget) { 'Repoint' } else { 'Create' })
        if ($Retarget)
        {
            [System.IO.Directory]::Delete($skillsLink, $false)
        }
        New-Item -ItemType $script:linkType -Path $skillsLink -Target $ownSkills.FullName | Out-Null

        $warning = InModuleScope CopilotAtelier -Parameters @{ Plan = $plan; LinkType = $script:linkType } {
            param ($Plan, $LinkType)
            $null = Set-CopilotAtelierCliHome -Plan $Plan -LinkItemType $LinkType -Confirm:$false -WarningVariable homeWarning -WarningAction SilentlyContinue
            @($homeWarning | ForEach-Object -Process { $_.Message })
        }

        [System.IO.Path]::GetFullPath([string] @((Get-Item -LiteralPath $skillsLink -Force).Target)[0]).TrimEnd([char[]] '\/') |
            Should -Be $ownSkills.FullName.TrimEnd([char[]] '\/')
        $warning -join "`n" | Should -BeLike '*skills*changed while this installation ran*'
        [System.IO.Path]::GetFullPath([string] @((Get-Item -LiteralPath (Join-Path $script:cliHome 'hooks') -Force).Target)[0]).TrimEnd([char[]] '\/') |
            Should -Be (Join-Path $targetPath 'hooks') -Because 'a link the user left alone is still created or re-pointed'
    }

    It 'Should decide whether a link still reaches the Canonical target with the comparer it is given, <Case>' -ForEach @(
        @{ Case = 'ignoring letter case'; IgnoreCase = $true }
        @{ Case = 'matching letter case'; IgnoreCase = $false }
    ) {
        # Uninstall decides with this comparer which links reach the target, so the manifest follows the same decision (RR20-10).
        $comparer = if ($IgnoreCase) { [System.StringComparer]::OrdinalIgnoreCase } else { [System.StringComparer]::Ordinal }
        $plan = [pscustomobject] @{
            Path           = $script:cliHome
            TargetPath     = $script:profile.TargetPath.ToUpperInvariant()
            HasManifest    = $true
            RecordedTarget = $script:profile.TargetPath
            Applies        = $true
            Remove         = @()
            PreservedFiles = @()
            Staging        = @()
        }
        $plan.TargetPath | Should -Not -BeExactly $script:profile.TargetPath -Because 'the plan spells the target in other letters'
        # The manifest names the target as the plan does, as it would have when the plan was made; only the links differ in letter case.
        $manifest = Get-Content -LiteralPath $script:cliManifest -Raw | ConvertFrom-Json
        $manifest.canonicalTarget = $plan.TargetPath
        [System.IO.File]::WriteAllText($script:cliManifest, ($manifest | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))

        $result = InModuleScope CopilotAtelier -Parameters @{ Plan = $plan; Comparer = $comparer } {
            param ($Plan, $Comparer)
            Remove-CopilotAtelierCliHome -Plan $Plan -LinkComparer $Comparer -Confirm:$false
        }

        $result.ManifestKept | Should -Be $IgnoreCase
        Test-Path -LiteralPath $script:cliManifest -PathType Leaf | Should -Be $IgnoreCase
    }

    It 'Should keep a folder that filled after the plan, where the plan created a link, and say so' {
        $skillsLink = Join-Path $script:cliHome 'skills'
        [System.IO.Directory]::Delete($skillsLink, $false)
        New-Item -ItemType Directory -Path $skillsLink | Out-Null
        $variant = @(Get-CopilotAtelierClientAdapter -Client 'copilot-cli' -ContentPath $script:profile.ContentPath)
        $plan = InModuleScope CopilotAtelier -Parameters @{ HomePath = $script:cliHome; TargetPath = $script:profile.TargetPath; Variant = $variant } {
            param ($HomePath, $TargetPath, $Variant)
            Get-CopilotAtelierCliHomePlan -Path $HomePath -TargetPath $TargetPath -Variant $Variant
        }
        @($plan.Link | Where-Object -Property Name -EQ -Value 'skills').Action | Should -Be 'Create' -Because 'an empty folder is planned to become the link'
        Set-Content -LiteralPath (Join-Path $skillsLink 'mine.md') -Value 'a file of the user''s own'

        $warning = InModuleScope CopilotAtelier -Parameters @{ Plan = $plan; LinkType = $script:linkType } {
            param ($Plan, $LinkType)
            $null = Set-CopilotAtelierCliHome -Plan $Plan -LinkItemType $LinkType -Confirm:$false -WarningVariable homeWarning -WarningAction SilentlyContinue
            @($homeWarning | ForEach-Object -Process { $_.Message })
        }

        Test-Path -LiteralPath (Join-Path $skillsLink 'mine.md') -PathType Leaf | Should -BeTrue
        (Get-Item -LiteralPath $skillsLink -Force).Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint) | Should -BeFalse
        $warning -join "`n" | Should -BeLike '*skills*changed while this installation ran*'
    }

    It 'Should create no agents folder through a home that became a link after the plan' {
        $freshHome = Join-Path $TestDrive ('fresh-home-' + [guid]::NewGuid().ToString('N'))
        $outside = New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))) -Force
        $variant = @(Get-CopilotAtelierClientAdapter -Client 'copilot-cli' -ContentPath $script:profile.ContentPath)
        $plan = InModuleScope CopilotAtelier -Parameters @{ HomePath = $freshHome; TargetPath = $script:profile.TargetPath; Variant = $variant } {
            param ($HomePath, $TargetPath, $Variant)
            Get-CopilotAtelierCliHomePlan -Path $HomePath -TargetPath $TargetPath -Variant $Variant
        }
        New-Item -ItemType $script:linkType -Path $freshHome -Target $outside.FullName | Out-Null

        {
            InModuleScope CopilotAtelier -Parameters @{ Plan = $plan; LinkType = $script:linkType } {
                param ($Plan, $LinkType)
                Set-CopilotAtelierCliHome -Plan $Plan -LinkItemType $LinkType -Confirm:$false
            }
        } | Should -Throw -Because 'the apply refuses a home that became a link'

        @(Get-ChildItem -LiteralPath $outside.FullName -Force) | Should -HaveCount 0 -Because 'nothing is created through the link'
    }

    It 'Should leave the home as it is when its manifest names another Canonical target by the time the removal starts' {
        $plan = InModuleScope CopilotAtelier -Parameters @{ HomePath = $script:cliHome; TargetPath = $script:profile.TargetPath } {
            param ($HomePath, $TargetPath)
            Get-CopilotAtelierCliHomeRemovalPlan -Path $HomePath -TargetPath $TargetPath
        }
        $plan.Applies | Should -BeTrue
        # An installation into another Canonical target, which holds another lock, rewrote the manifest meanwhile.
        $secondTarget = Join-Path $script:profile.HomePath 'SecondTarget'
        $manifest = Get-Content -LiteralPath $script:cliManifest -Raw | ConvertFrom-Json
        $manifest.canonicalTarget = $secondTarget
        [System.IO.File]::WriteAllText($script:cliManifest, ($manifest | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))

        $outcome = InModuleScope CopilotAtelier -Parameters @{ Plan = $plan } {
            param ($Plan)
            $result = Remove-CopilotAtelierCliHome -Plan $Plan -LinkComparer (Get-CopilotAtelierPathComparer -Path $Plan.TargetPath) -Confirm:$false -WarningVariable homeWarning -WarningAction SilentlyContinue
            [pscustomobject] @{ Result = $result; Warning = @($homeWarning | ForEach-Object -Process { $_.Message }) }
        }

        (Get-Content -LiteralPath $script:cliManifest -Raw | ConvertFrom-Json).canonicalTarget | Should -Be $secondTarget
        Test-Path -LiteralPath $script:cliVariant -PathType Leaf | Should -BeTrue
        $outcome.Result.ManifestKept | Should -BeFalse -Because 'the manifest is no longer this removal''s, so the Deployment record may go'
        $outcome.Warning -join "`n" | Should -BeLike '*serves another Canonical target*'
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
