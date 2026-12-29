BeforeAll {
    $script:projectPath = Convert-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')
    . (Join-Path $script:projectPath 'tests/Helpers/DeploymentProfile.ps1')
    . (Join-Path $script:projectPath 'tests/Helpers/ContributorProfileFixture.ps1')
    Import-CopilotAtelierTestModule -ProjectPath $script:projectPath

    # Uninstall reads COPILOT_ALLOW_ALL; the fake keeps every case here off the real user environment.
    . (Join-Path $script:projectPath 'tests/Helpers/EnvironmentVariableFake.ps1')
    Mock -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName CopilotAtelier -MockWith $script:fakeEnvironmentMock
    Assert-FakeEnvironment

    $script:emptyGitConfig = Join-Path $TestDrive 'empty.gitconfig'
    Set-Content -LiteralPath $script:emptyGitConfig -Value '' -Encoding ascii
    $script:gitIsolation = @{ GIT_CONFIG_GLOBAL = $script:emptyGitConfig; GIT_CONFIG_NOSYSTEM = '1' }

    function script:Get-OwnedFileState
    {
        param ([string] $TargetPath)

        @(Get-ChildItem -LiteralPath $TargetPath -Recurse -File -Force |
                Where-Object -FilterScript { $_.FullName -notmatch '[\\/]contributor[\\/]' } |
                ForEach-Object -Process { '{0}:{1}' -f $_.FullName, (Get-FileHash -LiteralPath $_.FullName).Hash })
    }

    function script:Set-TestLevel
    {
        $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $folder -Force | Out-Null
        Push-Location -LiteralPath $folder
        try
        {
            Use-ContributorEnvironment -Variable $script:gitIsolation -ScriptBlock {
                $null = Set-CopilotAtelierContributorProfile -KnowledgeArea 'Kerberos' -Level 'new' -Confirm:$false
            }
        }
        finally
        {
            Pop-Location
        }
    }
}

Describe 'Uninstall-CopilotAtelier' -Tag 'Unit' {
    BeforeEach {
        $script:profile = New-CopilotAtelierTestProfile -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))) -ProjectPath $script:projectPath
        $script:installation = Install-CopilotAtelier -ContentPath $script:profile.ContentPath -SkipCopilotCliEnvironment
        $script:recordPath = Join-Path $script:profile.TargetPath '.copilotatelier.json'
    }

    AfterEach {
        Restore-CopilotAtelierTestProfile -Original $script:profile.Original
    }

    It 'Should remove owned files and empty Discovery links but preserve user configuration' {
        Get-Command -Name Uninstall-CopilotAtelier -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
        $settingsHash = (Get-FileHash -LiteralPath $script:installation.SettingsPath).Hash

        $result = Uninstall-CopilotAtelier -Confirm:$false

        $result.RemovedFiles.Count | Should -BeGreaterThan 4
        Test-Path -LiteralPath $script:profile.TargetPath | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:profile.CopilotRoot 'skills') | Should -BeFalse
        @(Get-ChildItem -LiteralPath $script:profile.CopilotRoot -Force) | Should -HaveCount 0
        (Get-FileHash -LiteralPath $script:installation.SettingsPath).Hash | Should -Be $settingsHash
        { Uninstall-CopilotAtelier -Confirm:$false } | Should -Not -Throw
    }

    It 'Should preserve modified files and untracked files with their Discovery link' {
        Get-Command -Name Uninstall-CopilotAtelier -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
        $modifiedFile = Join-Path $script:profile.TargetPath 'skills/marker.md'
        $personalFile = Join-Path $script:profile.TargetPath 'skills/personal.md'
        Set-Content -LiteralPath $modifiedFile -Value 'modified workflow'
        Set-Content -LiteralPath $personalFile -Value 'personal workflow'

        $result = Uninstall-CopilotAtelier -Confirm:$false

        Get-Content -LiteralPath $modifiedFile -Raw | Should -Match 'modified workflow'
        Get-Content -LiteralPath $personalFile -Raw | Should -Match 'personal workflow'
        $result.PreservedFiles | Should -Contain 'skills/marker.md'
        Test-Path -LiteralPath (Join-Path $script:profile.CopilotRoot 'skills') | Should -BeTrue
        Test-Path -LiteralPath $script:recordPath | Should -BeTrue
    }

    It 'Should make no filesystem changes under WhatIf' {
        Get-Command -Name Uninstall-CopilotAtelier -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
        $before = @(Get-ChildItem -LiteralPath $script:profile.TargetPath -Recurse -File -Force | Get-FileHash | ForEach-Object { "$($_.Path):$($_.Hash)" })

        Uninstall-CopilotAtelier -WhatIf | Out-Null

        $after = @(Get-ChildItem -LiteralPath $script:profile.TargetPath -Recurse -File -Force | Get-FileHash | ForEach-Object { "$($_.Path):$($_.Hash)" })
        $after | Should -Be $before
    }

    It 'Should preserve a legacy deployment with no ownership hashes' {
        Get-Command -Name Uninstall-CopilotAtelier -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
        '{"Version":"1.0.0","ContentPath":"old"}' | Set-Content -LiteralPath $script:recordPath

        $result = Uninstall-CopilotAtelier -Confirm:$false

        $result.RemovedFiles.Count | Should -Be 0
        Test-Path -LiteralPath (Join-Path $script:profile.TargetPath 'skills/marker.md') | Should -BeTrue
    }

    It 'Should reject unsafe record path <Path> before deleting anything' -ForEach @(
        @{ Path = '../outside.md' }
        @{ Path = 'skills/../../outside.md' }
        @{ Path = 'skills/marker.md:stream' }
        @{ Path = 'skills\marker.md' }
        @{ Path = 'skills//marker.md' }
        @{ Path = 'skills/marker.md.' }
        @{ Path = 'skills/NUL' }
        @{ Path = '/skills/marker.md' }
    ) {
        Get-Command -Name Uninstall-CopilotAtelier -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
        $record = Get-Content -LiteralPath $script:recordPath -Raw | ConvertFrom-Json
        $record.Files[-1].Path = $Path
        $record | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:recordPath

        { Uninstall-CopilotAtelier -Confirm:$false } | Should -Throw -ExpectedMessage '*Invalid Deployment record*'

        Test-Path -LiteralPath (Join-Path $script:profile.TargetPath 'agents/marker.md') | Should -BeTrue
    }

    It 'Should refuse a reparse-point directory without following it' {
        Get-Command -Name Uninstall-CopilotAtelier -ErrorAction SilentlyContinue | Should -Not -BeNullOrEmpty
        $skillPath = Join-Path $script:profile.TargetPath 'skills'
        $outside = Join-Path $TestDrive 'outside-uninstall'
        New-Item -ItemType Directory -Path $outside -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $outside 'marker.md') -Value 'outside content'
        Remove-Item -LiteralPath $skillPath -Recurse -Force
        $linkType = if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) { 'Junction' } else { 'SymbolicLink' }
        New-Item -ItemType $linkType -Path $skillPath -Target $outside | Out-Null
        try
        {
            { Uninstall-CopilotAtelier -Confirm:$false } | Should -Throw -ExpectedMessage '*reparse point*'
            Get-Content -LiteralPath (Join-Path $outside 'marker.md') -Raw | Should -Match 'outside content'
            Test-Path -LiteralPath (Join-Path $script:profile.TargetPath 'agents/marker.md') | Should -BeTrue
        }
        finally
        {
            [IO.Directory]::Delete($skillPath, $false)
        }
    }

    It 'Should reject invalid ownership metadata <Case> before deleting files' -ForEach @(
        @{ Case = 'string schema'; Change = { param($Record) $Record.SchemaVersion = '1' } }
        @{ Case = 'Boolean schema'; Change = { param($Record) $Record.SchemaVersion = $true } }
        @{ Case = 'future schema'; Change = { param($Record) $Record.SchemaVersion = 2 } }
        @{ Case = 'duplicate path'; Change = { param($Record) $Record.Files[-1].Path = $Record.Files[0].Path } }
        @{ Case = 'invalid hash'; Change = { param($Record) $Record.Files[0].Sha256 = 'invalid' } }
    ) {
        $record = Get-Content -LiteralPath $script:recordPath -Raw | ConvertFrom-Json
        & $Change $record
        $record | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $script:recordPath

        { Uninstall-CopilotAtelier -Confirm:$false } | Should -Throw -ExpectedMessage '*Invalid Deployment record*'
        Test-Path -LiteralPath (Join-Path $script:profile.TargetPath 'agents/marker.md') | Should -BeTrue
    }

    It 'Should reject a singleton array instead of treating its element as the record' {
        $recordText = Get-Content -LiteralPath $script:recordPath -Raw
        ('[' + $recordText + ']') | Set-Content -LiteralPath $script:recordPath

        { Uninstall-CopilotAtelier -Confirm:$false } | Should -Throw -ExpectedMessage '*Invalid Deployment record*'
        Test-Path -LiteralPath (Join-Path $script:profile.TargetPath 'agents/marker.md') | Should -BeTrue
    }

    It 'Should reject a filesystem root even during a preview' {
        { Uninstall-CopilotAtelier -TargetPath ([IO.Path]::GetPathRoot($TestDrive)) -WhatIf } |
            Should -Throw -ExpectedMessage '*filesystem root*'
    }
}

Describe 'Uninstall-CopilotAtelier with a Copilot CLI home' -Tag 'Unit' {
    BeforeEach {
        $script:profile = New-CopilotAtelierTestProfile -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))) -ProjectPath $script:projectPath
        $script:adaptedProfile = @(Copy-CopilotAtelierAdaptedProfile -ProjectPath $script:projectPath -ContentPath $script:profile.ContentPath)
        $script:installation = Install-CopilotAtelier -ContentPath $script:profile.ContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment
        $script:cliHome = Join-Path $script:profile.HomePath '.copilot-atelier-cli'
        $script:cliVariant = Join-Path $script:cliHome 'agents/software-engineer.agent.md'
        $script:cliManifest = Join-Path $script:cliHome '.copilot-atelier-cli-home.json'
        $script:cliRecord = Join-Path $script:profile.TargetPath '.copilotatelier.json'
        $script:linkType = if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) { 'Junction' } else { 'SymbolicLink' }
    }

    AfterEach {
        Restore-CopilotAtelierTestProfile -Original $script:profile.Original
    }

    It 'Should remove the variant, the links, the manifest, and the then empty Copilot CLI home' {
        $result = Uninstall-CopilotAtelier -Confirm:$false

        Test-Path -LiteralPath $script:cliHome | Should -BeFalse
        $result.CopilotCliHome.RemovedFiles | Should -Contain 'agents/software-engineer.agent.md'
        Test-Path -LiteralPath $script:profile.TargetPath | Should -BeFalse
    }

    It 'Should keep the files the Copilot CLI wrote into its home' {
        Set-Content -LiteralPath (Join-Path $script:cliHome 'config.json') -Value '{}'
        $session = New-Item -ItemType Directory -Path (Join-Path $script:cliHome 'session-state/probe') -Force
        Set-Content -LiteralPath (Join-Path $session.FullName 'events.jsonl') -Value '{}'

        Uninstall-CopilotAtelier -Confirm:$false | Out-Null

        Test-Path -LiteralPath (Join-Path $script:cliHome 'config.json') -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $session.FullName 'events.jsonl') -PathType Leaf | Should -BeTrue
        # Listed rather than tested with Test-Path, which follows a link and so misses one left dangling.
        @(Get-ChildItem -LiteralPath $script:cliHome -Force | ForEach-Object -Process { $_.Name } | Sort-Object) |
            Should -Be @('config.json', 'session-state') -Because 'everything else in the home belongs to this module'
    }

    It 'Should preserve a variant changed in the Copilot CLI home, with its manifest' {
        Set-Content -LiteralPath $script:cliVariant -Value 'my own variant'

        $result = Uninstall-CopilotAtelier -Confirm:$false -WarningAction SilentlyContinue

        Get-Content -LiteralPath $script:cliVariant -Raw | Should -Match 'my own variant'
        Test-Path -LiteralPath $script:cliManifest -PathType Leaf | Should -BeTrue
        $result.CopilotCliHome.PreservedFiles | Should -Contain 'agents/software-engineer.agent.md'
        Test-Path -LiteralPath $script:cliRecord -PathType Leaf | Should -BeTrue -Because 'the home keeps its manifest, so a later run must still reach it'
    }

    It 'Should reject a Copilot CLI home manifest with a path outside its agents folder before removing anything' {
        $manifest = Get-Content -LiteralPath $script:cliManifest -Raw | ConvertFrom-Json
        $manifest.files[0].path = '../outside.md'
        [System.IO.File]::WriteAllText($script:cliManifest, ($manifest | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))
        $before = Get-OwnedFileState -TargetPath $script:profile.TargetPath

        { Uninstall-CopilotAtelier -Confirm:$false } | Should -Throw -ExpectedMessage '*not an agents/<name>.agent.md path*'

        Get-OwnedFileState -TargetPath $script:profile.TargetPath | Should -Be $before
        Test-Path -LiteralPath $script:cliVariant -PathType Leaf | Should -BeTrue
    }

    It 'Should refuse an agents folder that is a link before removing anything' {
        $elsewhere = New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))) -Force
        # Every adapted variant goes, so the agents folder can become a link.
        Get-ChildItem -LiteralPath (Split-Path $script:cliVariant -Parent) -File -Force | Remove-Item -Force
        [System.IO.Directory]::Delete((Split-Path $script:cliVariant -Parent), $false)
        $linkType = if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) { 'Junction' } else { 'SymbolicLink' }
        New-Item -ItemType $linkType -Path (Split-Path $script:cliVariant -Parent) -Target $elsewhere.FullName | Out-Null
        $before = Get-OwnedFileState -TargetPath $script:profile.TargetPath

        { Uninstall-CopilotAtelier -Confirm:$false } | Should -Throw -ExpectedMessage '*plain folder*'

        Get-OwnedFileState -TargetPath $script:profile.TargetPath | Should -Be $before
        Test-Path -LiteralPath (Join-Path $script:profile.CopilotRoot 'instructions') | Should -BeTrue
    }

    It 'Should remove the links and the home on a later Uninstall after keeping a link for a preserved file' {
        $edited = Join-Path $script:profile.TargetPath 'instructions/marker.md'
        Set-Content -LiteralPath $edited -Value 'my own instruction'

        Uninstall-CopilotAtelier -Confirm:$false -WarningAction SilentlyContinue | Out-Null
        Test-Path -LiteralPath (Join-Path $script:cliHome 'instructions') | Should -BeTrue -Because 'the link still reaches the preserved file'
        Test-Path -LiteralPath $script:cliManifest -PathType Leaf | Should -BeTrue -Because 'a link of the home still reaches the Canonical target, so a later run must still find the home'
        Remove-Item -LiteralPath $edited -Force
        Uninstall-CopilotAtelier -Confirm:$false | Out-Null

        Test-Path -LiteralPath $script:cliHome | Should -BeFalse
    }

    It 'Should remove the links of a home whose manifest is gone and keep the variant no manifest records' {
        Remove-Item -LiteralPath $script:cliManifest -Force

        $result = Uninstall-CopilotAtelier -Confirm:$false

        @(Get-ChildItem -LiteralPath $script:cliHome -Force | ForEach-Object -Process { $_.Name }) |
            Should -Be @('agents') -Because 'the links reached the removed Canonical target, and the unrecorded variant is not this module''s to remove'
        Test-Path -LiteralPath $script:cliVariant -PathType Leaf | Should -BeTrue
        @($result.CopilotCliHome.RemovedFiles) | Should -HaveCount 0
    }

    It 'Should leave a home that links to another Canonical target alone' {
        $secondTarget = Join-Path $script:profile.HomePath 'SecondTarget'
        Install-CopilotAtelier -ContentPath $script:profile.ContentPath -TargetPath $secondTarget -IncludeCopilotCliHome -SkipCopilotCliEnvironment | Out-Null

        $result = Uninstall-CopilotAtelier -Confirm:$false

        Test-Path -LiteralPath $script:cliVariant -PathType Leaf | Should -BeTrue
        Test-Path -LiteralPath $script:cliManifest -PathType Leaf | Should -BeTrue
        [System.IO.Path]::GetFullPath([string] @((Get-Item -LiteralPath (Join-Path $script:cliHome 'hooks') -Force).Target)[0]).TrimEnd([char[]] '\/') |
            Should -Be (Join-Path $secondTarget 'hooks')
        @($result.CopilotCliHome.RemovedFiles) | Should -HaveCount 0
    }

    It 'Should name the Copilot CLI variants in its preview without removing them' {
        $preview = Uninstall-CopilotAtelier -WhatIf

        $preview.CopilotCliHome.PlannedFiles | Should -Contain 'agents/software-engineer.agent.md'
        Test-Path -LiteralPath $script:cliVariant -PathType Leaf | Should -BeTrue
    }

    It 'Should name the Copilot CLI home in its confirmation text' {
        $transcript = Join-Path $TestDrive ('whatif-{0}.txt' -f [guid]::NewGuid().ToString('N'))
        Start-Transcript -LiteralPath $transcript | Out-Null
        try
        {
            Uninstall-CopilotAtelier -WhatIf | Out-Null
        }
        finally
        {
            Stop-Transcript | Out-Null
        }

        ((Get-Content -LiteralPath $transcript -Raw) -replace '\r?\n', '') |
            Should -BeLike ("*$($script:adaptedProfile.Count) Copilot CLI variant(s) with the links of the Copilot CLI home '" + $script:cliHome + "'*")
    }

    It 'Should uninstall and leave a home without a manifest as it is when <Case>' -ForEach @(
        @{ Case = 'its agents folder is a link'; Layout = 'AgentsLink' }
        @{ Case = 'the home is a link'; Layout = 'HomeLink' }
        @{ Case = 'a file is in its place'; Layout = 'HomeFile' }
    ) {
        $elsewhere = New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))) -Force
        Set-Content -LiteralPath (Join-Path $elsewhere.FullName 'mine.agent.md') -Value 'an agent of the user''s own'
        Remove-Item -LiteralPath $script:cliManifest -Force
        # Every adapted variant goes, so the agents folder can be removed without recursion.
        Get-ChildItem -LiteralPath (Split-Path $script:cliVariant -Parent) -File -Force | Remove-Item -Force
        [System.IO.Directory]::Delete((Split-Path $script:cliVariant -Parent), $false)
        if ($Layout -eq 'AgentsLink')
        {
            New-Item -ItemType $script:linkType -Path (Join-Path $script:cliHome 'agents') -Target $elsewhere.FullName | Out-Null
        }
        else
        {
            foreach ($name in @('instructions', 'hooks', 'skills'))
            {
                [System.IO.Directory]::Delete((Join-Path $script:cliHome $name), $false)
            }
            [System.IO.Directory]::Delete($script:cliHome, $false)
            if ($Layout -eq 'HomeLink')
            {
                New-Item -ItemType $script:linkType -Path $script:cliHome -Target $elsewhere.FullName | Out-Null
            }
            else
            {
                Set-Content -LiteralPath $script:cliHome -Value 'a file in the place of the home'
            }
        }

        { Uninstall-CopilotAtelier -WhatIf -WarningAction SilentlyContinue } | Should -Not -Throw
        $result = Uninstall-CopilotAtelier -Confirm:$false -WarningVariable cliWarning -WarningAction SilentlyContinue

        Test-Path -LiteralPath $script:profile.TargetPath | Should -BeFalse -Because 'the deployment is removed all the same'
        $result.CopilotCliHome | Should -BeNullOrEmpty
        Get-Content -LiteralPath (Join-Path $elsewhere.FullName 'mine.agent.md') -Raw | Should -Match 'of the user''s own'
        (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*Copilot CLI home*has no manifest*'
    }

    It 'Should preserve a variant that is a link and keep the Deployment record, so a later run finishes the home' {
        $outside = Join-Path $TestDrive ([guid]::NewGuid().ToString('N') + '.md')
        Set-Content -LiteralPath $outside -Value 'a file outside the home'
        Remove-Item -LiteralPath $script:cliVariant -Force
        try
        {
            New-Item -ItemType SymbolicLink -Path $script:cliVariant -Target $outside -ErrorAction Stop | Out-Null
        }
        catch
        {
            Set-ItResult -Skipped -Because "this account cannot create a symbolic link: $($_.Exception.Message)"
            return
        }

        $result = Uninstall-CopilotAtelier -Confirm:$false -WarningVariable cliWarning -WarningAction SilentlyContinue

        Get-Content -LiteralPath $outside -Raw | Should -Match 'outside the home'
        (Get-Item -LiteralPath $script:cliVariant -Force).Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint) | Should -BeTrue
        $result.CopilotCliHome.PreservedFiles | Should -Contain 'agents/software-engineer.agent.md'
        (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*software-engineer.agent.md*is a link*'
        Test-Path -LiteralPath $script:cliRecord -PathType Leaf | Should -BeTrue

        Remove-Item -LiteralPath $script:cliVariant -Force
        Uninstall-CopilotAtelier -Confirm:$false | Out-Null

        Test-Path -LiteralPath $script:cliHome | Should -BeFalse
        Test-Path -LiteralPath $script:profile.TargetPath | Should -BeFalse
    }

    It 'Should keep the Deployment record when the home cannot be finished, so a later run finishes it' {
        # The filter runs in the module's scope, which sees the process environment but not TestDrive:.
        Mock -CommandName Remove-Item -ModuleName CopilotAtelier -ParameterFilter {
            $LiteralPath -like '*.copilot-atelier-cli*software-engineer.agent.md' -and $env:COPILOT_ATELIER_TEST_HOLD -eq '1'
        } -MockWith { throw 'The process cannot access the file because it is being used by another process.' }

        $env:COPILOT_ATELIER_TEST_HOLD = '1'
        try
        {
            { Uninstall-CopilotAtelier -Confirm:$false } | Should -Throw -ExpectedMessage '*being used by another process*'
        }
        finally
        {
            Remove-Item -LiteralPath Env:COPILOT_ATELIER_TEST_HOLD -ErrorAction SilentlyContinue
        }
        Test-Path -LiteralPath $script:cliRecord -PathType Leaf | Should -BeTrue -Because 'without the record no later run reaches the home'

        Uninstall-CopilotAtelier -Confirm:$false | Out-Null

        Test-Path -LiteralPath $script:cliHome | Should -BeFalse
        Test-Path -LiteralPath $script:profile.TargetPath | Should -BeFalse
    }

    It 'Should keep the Deployment record while a home link still reaches a Canonical folder, so a later run finishes the home' {
        $ownSkill = Join-Path $script:profile.TargetPath 'skills/my-own-skill/SKILL.md'
        New-Item -ItemType Directory -Path (Split-Path $ownSkill -Parent) -Force | Out-Null
        Set-Content -LiteralPath $ownSkill -Value 'a Skill of the user''s own'

        Uninstall-CopilotAtelier -Confirm:$false -WarningAction SilentlyContinue | Out-Null
        Test-Path -LiteralPath $script:cliManifest -PathType Leaf | Should -BeTrue -Because 'the home''s skills link still reaches the Canonical skills folder'
        Test-Path -LiteralPath $script:cliRecord -PathType Leaf | Should -BeTrue

        Remove-Item -LiteralPath (Split-Path $ownSkill -Parent) -Recurse -Force
        Uninstall-CopilotAtelier -Confirm:$false | Out-Null

        Test-Path -LiteralPath $script:cliHome | Should -BeFalse
        # Listed rather than tested with Test-Path, which follows a link and so misses one left dangling.
        @(Get-ChildItem -LiteralPath $script:profile.CopilotRoot -Force -ErrorAction SilentlyContinue | Where-Object -Property Name -EQ -Value 'skills') | Should -HaveCount 0
        Test-Path -LiteralPath $script:profile.TargetPath | Should -BeFalse
    }

    It 'Should warn when no Deployment record is left but the home still serves the Canonical target' {
        Remove-Item -LiteralPath $script:cliRecord -Force

        Uninstall-CopilotAtelier -Confirm:$false -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

        Test-Path -LiteralPath $script:cliManifest -PathType Leaf | Should -BeTrue
        (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*no Deployment record*Copilot CLI home*manifest first*-SkipCopilotCliEnvironment*Uninstall-CopilotAtelier*'
    }

    It 'Should name the edited variant and how to finish the home on every Uninstall while it stays edited' {
        Set-Content -LiteralPath $script:cliVariant -Value 'my own variant'

        foreach ($run in 1..2)
        {
            Uninstall-CopilotAtelier -Confirm:$false -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" |
                Should -BeLike ('*Kept the Deployment record*because*' + $script:cliVariant + '*restore or remove*Uninstall-CopilotAtelier*') -Because "run $run must say what keeps the home and how to finish it"
        }

        Remove-Item -LiteralPath $script:cliVariant -Force
        Uninstall-CopilotAtelier -Confirm:$false | Out-Null

        Test-Path -LiteralPath $script:cliHome | Should -BeFalse
        Test-Path -LiteralPath $script:cliRecord | Should -BeFalse
    }

    It 'Should remove a staging file an interrupted write left, so the home goes too' {
        $stage = Join-Path $script:cliHome ('agents/.copilot-atelier-cli-{0}.tmp' -f [guid]::NewGuid().ToString('N'))
        Set-Content -LiteralPath $stage -Value 'half a write'

        Uninstall-CopilotAtelier -Confirm:$false | Out-Null

        Test-Path -LiteralPath $script:cliHome | Should -BeFalse
    }
}

Describe 'Uninstall-CopilotAtelier with a contributor profile' -Tag 'Unit' {
    BeforeEach {
        $script:profile = New-CopilotAtelierTestProfile -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))) -ProjectPath $script:projectPath
        $null = Install-CopilotAtelier -ContentPath $script:profile.ContentPath -SkipCopilotCliEnvironment -Confirm:$false
        $script:contributorFolder = Join-Path $script:profile.TargetPath 'contributor'
        $script:registrationPath = Join-Path $script:profile.CopilotRoot 'hooks/contributor-profile.json'
    }

    AfterEach {
        Restore-CopilotAtelierTestProfile -Original $script:profile.Original
    }

    It 'Should remove an unchanged registration first and keep the profile as personal content' {
        Set-TestLevel
        Test-Path -LiteralPath $script:registrationPath | Should -BeTrue
        $profilePath = Join-Path $script:contributorFolder 'profile.json'
        $profileHash = (Get-FileHash -LiteralPath $profilePath).Hash

        # Uninstall reads only the registration record, so a lock on the profile cannot stop it.
        $lock = [System.IO.FileStream]::new($profilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::None)
        try
        {
            $result = Uninstall-CopilotAtelier -Confirm:$false
        }
        finally
        {
            $lock.Dispose()
        }

        $result.ContributorRegistration | Should -Be 'removed'
        Test-Path -LiteralPath (Join-Path $script:contributorFolder 'registration.json') | Should -BeFalse
        Test-Path -LiteralPath (Join-Path $script:profile.TargetPath 'hooks/scripts/Add-FamiliarityContext.ps1') | Should -BeFalse
        (Get-FileHash -LiteralPath $profilePath).Hash | Should -Be $profileHash
    }

    It 'Should stop before removing anything when a foreign registration exists' {
        Set-Content -LiteralPath $script:registrationPath -Value '{"hooks":{}}' -Encoding ascii
        $before = Get-OwnedFileState -TargetPath $script:profile.TargetPath

        { Uninstall-CopilotAtelier -Confirm:$false } | Should -Throw -ExpectedMessage '*stopped before removing anything*contributor-profile.json*foreign*'

        Get-OwnedFileState -TargetPath $script:profile.TargetPath | Should -Be $before
    }

    It 'Should stop before removing anything while a registration record waits for its file' {
        # OneDrive delivered the record of a registration another machine created, but not the file yet.
        New-Item -ItemType Directory -Path $script:contributorFolder -Force | Out-Null
        $recordPath = Join-Path $script:contributorFolder 'registration.json'
        Set-Content -LiteralPath $recordPath -Encoding ascii -Value ('{{"schemaVersion":1,"operation":"create","state":"complete","sha256":"{0}","updatedUtc":"2026-10-06T09:00:00Z"}}' -f ('A' * 64))
        $record = Get-Content -LiteralPath $recordPath -Raw
        $before = Get-OwnedFileState -TargetPath $script:profile.TargetPath

        { Uninstall-CopilotAtelier -Confirm:$false } | Should -Throw -ExpectedMessage '*stopped before removing anything*contributor-profile.json*pending*'

        Get-OwnedFileState -TargetPath $script:profile.TargetPath | Should -Be $before
        Get-Content -LiteralPath $recordPath -Raw | Should -Be $record
    }

    It 'Should remove an owned registration that an earlier template wrote' {
        Set-TestLevel
        $recordPath = Join-Path $script:contributorFolder 'registration.json'
        $earlier = (Get-Content -LiteralPath $script:registrationPath -Raw).Replace('"timeout": 20', '"timeout": 25')
        [System.IO.File]::WriteAllText($script:registrationPath, $earlier, [System.Text.UTF8Encoding]::new($false))
        $earlierHash = (Get-FileHash -LiteralPath $script:registrationPath).Hash
        Set-Content -LiteralPath $recordPath -Encoding ascii -Value ('{{"schemaVersion":1,"operation":"create","state":"complete","sha256":"{0}","updatedUtc":"2026-10-06T09:00:00Z"}}' -f $earlierHash)

        $result = Uninstall-CopilotAtelier -Confirm:$false

        $result.ContributorRegistration | Should -Be 'removed'
        Test-Path -LiteralPath $script:registrationPath | Should -BeFalse
        Test-Path -LiteralPath $recordPath | Should -BeFalse
    }

    It 'Should stop before removing anything while another writer holds the profile lock' {
        Set-TestLevel
        $before = Get-OwnedFileState -TargetPath $script:profile.TargetPath
        $lock = [System.IO.FileStream]::new((Join-Path $script:contributorFolder 'profile.lock'), [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)

        try
        {
            { Uninstall-CopilotAtelier -Confirm:$false } | Should -Throw -ExpectedMessage '*stopped before removing anything*locked*'
        }
        finally
        {
            $lock.Dispose()
        }

        Get-OwnedFileState -TargetPath $script:profile.TargetPath | Should -Be $before
        Test-Path -LiteralPath $script:registrationPath | Should -BeTrue
    }

    It 'Should leave the contributor folder unread and unchanged on reinstall and repair' {
        Write-ContributorFixture -Case @{ Text = (New-ContributorFixtureProfile) } -Path (Join-Path $script:contributorFolder 'profile.json')
        Set-Content -LiteralPath (Join-Path $script:contributorFolder 'registration.json') -Value 'record' -Encoding ascii
        $before = @(Get-ChildItem -LiteralPath $script:contributorFolder -File | ForEach-Object -Process { '{0}:{1}' -f $_.Name, (Get-FileHash -LiteralPath $_.FullName).Hash })
        $locks = foreach ($name in 'profile.json', 'registration.json')
        {
            [System.IO.FileStream]::new((Join-Path $script:contributorFolder $name), [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::None)
        }

        try
        {
            { Install-CopilotAtelier -ContentPath $script:profile.ContentPath -SkipCopilotCliEnvironment -Confirm:$false } | Should -Not -Throw
            { Install-CopilotAtelier -ContentPath $script:profile.ContentPath -SkipCopilotCliEnvironment -Repair -Confirm:$false } | Should -Not -Throw
        }
        finally
        {
            $locks | ForEach-Object -Process { $_.Dispose() }
        }

        @(Get-ChildItem -LiteralPath $script:contributorFolder -File | ForEach-Object -Process { '{0}:{1}' -f $_.Name, (Get-FileHash -LiteralPath $_.FullName).Hash }) | Should -Be $before
    }
}

Describe 'Uninstall-CopilotAtelier and COPILOT_ALLOW_ALL' -Tag 'Unit' {
    BeforeEach {
        $script:profile = New-CopilotAtelierTestProfile -Root (Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))) -ProjectPath $script:projectPath
        $null = Install-CopilotAtelier -ContentPath $script:profile.ContentPath -SkipCopilotCliEnvironment
    }

    AfterEach {
        Restore-CopilotAtelierTestProfile -Original $script:profile.Original
        Reset-FakeEnvironment
    }

    It 'Should name a COPILOT_ALLOW_ALL that is on and how to remove it, and leave it on' {
        Reset-FakeEnvironment -User 'yes' -Process $null

        $result = Uninstall-CopilotAtelier -Confirm:$false -WarningVariable warning -WarningAction SilentlyContinue

        $result.RemovedFiles.Count | Should -BeGreaterThan 0
        $script:fakeEnvironment.User | Should -BeExactly 'yes'
        Should -Invoke -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName CopilotAtelier -ParameterFilter { $PesterBoundParameters.ContainsKey('Value') } -Times 0 -Exactly -Scope It
        $text = @($warning | ForEach-Object -Process { $_.Message }) -join "`n"
        $text | Should -Match "COPILOT_ALLOW_ALL is still 'yes' at User scope"
        $text | Should -Match 'runs every tool call without asking'
        $text | Should -Match ([regex]::Escape("[Environment]::SetEnvironmentVariable('COPILOT_ALLOW_ALL', [NullString]::Value, 'User')"))
    }
}
