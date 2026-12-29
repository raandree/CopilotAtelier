BeforeAll {
    $script:projectPath = Convert-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath '../../..')
    $script:moduleName = 'CopilotAtelier'

    # The subdirectory under output/ is a Sampler setting, so it is matched rather than hard-coded.
    $builtManifest = @(
        Get-ChildItem -Path (Join-Path -Path $script:projectPath -ChildPath "output/*/$script:moduleName/*/$script:moduleName.psd1") -ErrorAction SilentlyContinue |
            Sort-Object -Property { [System.Version] $_.Directory.Name } -Descending
    )

    if (-not $builtManifest)
    {
        throw "The built module '$script:moduleName' was not found. Run './build.ps1 -Tasks build' first."
    }

    Import-Module -Name $builtManifest[0].FullName -Force -ErrorAction Stop
    # Copy-CopilotAtelierAdaptedProfile stages every adapted profile a Copilot CLI home composes.
    . (Join-Path -Path $script:projectPath -ChildPath 'tests/Helpers/DeploymentProfile.ps1')

    # Installation and Uninstall-CopilotAtelier read COPILOT_ALLOW_ALL; the fake keeps every case here off the real user environment.
    . (Join-Path -Path $script:projectPath -ChildPath 'tests/Helpers/EnvironmentVariableFake.ps1')
    Mock -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName $script:moduleName -MockWith $script:fakeEnvironmentMock
    Assert-FakeEnvironment

    $script:sandboxVariableName = @(
        'APPDATA'
        'HOME'
        'OneDrive'
        'OneDriveCommercial'
        'OneDriveConsumer'
        'USERPROFILE'
        'XDG_CONFIG_HOME'
    )

    function Initialize-CustomizationContent
    {
        param
        (
            [Parameter(Mandatory = $true)]
            [System.String]
            $Path
        )

        foreach ($directoryName in @('com.github.copilot/agents', 'com.github.copilot/rules', 'skills', 'com.github.copilot/commands', 'com.github.copilot/hooks'))
        {
            $directoryPath = Join-Path -Path $Path -ChildPath $directoryName

            New-Item -ItemType Directory -Path $directoryPath -Force | Out-Null

            Set-Content -LiteralPath (Join-Path -Path $directoryPath -ChildPath 'marker.md') -Value "# $directoryName"
        }

        $keybindingPath = Join-Path -Path $Path -ChildPath 'keybindings'

        New-Item -ItemType Directory -Path $keybindingPath -Force | Out-Null

        @'
// A repository keybinding.
[
    { "key": "ctrl+k x", "command": "workbench.action.test" }
]
'@ | Set-Content -LiteralPath (Join-Path -Path $keybindingPath -ChildPath 'keybindings.json')
    }

    # The Copilot CLI home composes a variant of every adapted profile, so a content tree needs the real ones.
    function Add-AdaptedAgentProfile
    {
        param
        (
            [Parameter(Mandatory = $true)]
            [System.String]
            $Path
        )

        $null = Copy-CopilotAtelierAdaptedProfile -ProjectPath $script:projectPath -ContentPath $Path
    }

    function Enter-Sandbox
    {
        param
        (
            [Parameter(Mandatory = $true)]
            [System.String]
            $HomePath,

            [Parameter(Mandatory = $true)]
            [System.String]
            $ConfigPath
        )

        $original = @{}

        foreach ($name in $script:sandboxVariableName)
        {
            $original[$name] = [System.Environment]::GetEnvironmentVariable($name, 'Process')
        }

        New-Item -ItemType Directory -Path $HomePath, $ConfigPath -Force | Out-Null

        [System.Environment]::SetEnvironmentVariable('APPDATA', $ConfigPath, 'Process')
        [System.Environment]::SetEnvironmentVariable('HOME', $HomePath, 'Process')
        [System.Environment]::SetEnvironmentVariable('OneDrive', $null, 'Process')
        [System.Environment]::SetEnvironmentVariable('OneDriveCommercial', $null, 'Process')
        [System.Environment]::SetEnvironmentVariable('OneDriveConsumer', $null, 'Process')
        [System.Environment]::SetEnvironmentVariable('USERPROFILE', $HomePath, 'Process')
        [System.Environment]::SetEnvironmentVariable('XDG_CONFIG_HOME', $ConfigPath, 'Process')

        return $original
    }

    function Exit-Sandbox
    {
        param
        (
            [Parameter(Mandatory = $true)]
            [System.Collections.Hashtable]
            $Original
        )

        foreach ($name in $script:sandboxVariableName)
        {
            [System.Environment]::SetEnvironmentVariable($name, $Original[$name], 'Process')
        }
    }
}

Describe 'Install-CopilotAtelier' -Tag 'Unit' {
    Context 'When deploying into a clean profile' {
        BeforeAll {
            $script:contentPath = Join-Path -Path $TestDrive -ChildPath 'content'
            $script:homePath = Join-Path -Path $TestDrive -ChildPath 'clean-home'
            $script:configPath = Join-Path -Path $TestDrive -ChildPath 'clean-config'

            Initialize-CustomizationContent -Path $script:contentPath

            $script:original = Enter-Sandbox -HomePath $script:homePath -ConfigPath $script:configPath

            try
            {
                $script:result = Install-CopilotAtelier -ContentPath $script:contentPath -SkipCopilotCliEnvironment
            }
            finally
            {
                Exit-Sandbox -Original $script:original
            }

            $script:targetPath = Join-Path -Path $script:homePath -ChildPath 'CopilotAtelier'
            $script:settingsPath = $script:result.SettingsPath
            $script:settingsDirectory = Split-Path -Path $script:settingsPath -Parent
            $script:settings = Get-Content -LiteralPath $script:settingsPath -Raw | ConvertFrom-Json
        }

        It 'Should report the canonical target' {
            $script:result.TargetPath | Should -Be $script:targetPath
        }

        It 'Should copy <_> to the canonical target' -ForEach @('agents', 'instructions', 'skills', 'prompts', 'hooks') {
            $markerPath = Join-Path -Path (Join-Path -Path $script:targetPath -ChildPath $_) -ChildPath 'marker.md'

            Test-Path -LiteralPath $markerPath -PathType Leaf | Should -BeTrue
        }

        It 'Should record the deployed version' {
            $manifestPath = Join-Path -Path $script:targetPath -ChildPath '.copilotatelier.json'

            Test-Path -LiteralPath $manifestPath -PathType Leaf | Should -BeTrue

            $manifestText = Get-Content -LiteralPath $manifestPath -Raw
            $deployment = $manifestText | ConvertFrom-Json

            # A build can label the module as a preview; the record keeps the label.
            $module = Get-Module -Name $script:moduleName
            $expectedVersion = $module.Version.ToString()
            if ($module.PrivateData.PSData.Prerelease)
            {
                $expectedVersion = '{0}-{1}' -f $expectedVersion, $module.PrivateData.PSData.Prerelease
            }

            $deployment.Version | Should -Be $expectedVersion
            $deployment.ContentPath | Should -Be $script:contentPath
            $manifestText | Should -Match '"InstalledOn":\s*"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z"'
        }

        It 'Should record each deployed file with a relative path and SHA-256' {
            $deployment = Get-Content -LiteralPath (Join-Path $script:targetPath '.copilotatelier.json') -Raw |
                ConvertFrom-Json

            $deployment.SchemaVersion | Should -Be 1
            @($deployment.Files).Count | Should -Be 5

            foreach ($file in $deployment.Files)
            {
                $file.Path | Should -Match '^(agents|instructions|skills|prompts|hooks)/marker\.md$'
                $file.Sha256 | Should -Be (Get-FileHash -LiteralPath (Join-Path $script:targetPath $file.Path) -Algorithm SHA256).Hash
            }
        }

        It 'Should enable <Name>' -ForEach @(
            @{ Name = 'chat.includeApplyingInstructions'; Value = $true }
            @{ Name = 'chat.includeReferencedInstructions'; Value = $true }
            @{ Name = 'github.copilot.chat.agent.thinkingTool'; Value = $true }
            @{ Name = 'github.copilot.chat.search.semanticTextResults'; Value = $true }
            @{ Name = 'github.copilot.chat.skillTool.enabled'; Value = $true }
            @{ Name = 'github.copilot.chat.agent.maxRequests'; Value = 500 }
            @{ Name = 'gitlens.ai.vscode.model'; Value = 'copilot:claude-opus-5.5' }
        ) {
            $script:settings.$Name | Should -Be $Value
        }

        It 'Should register the prompt and hook discovery locations' {
            $script:settings.'chat.promptFilesLocations'.PSObject.Properties.Name |
                Should -Contain '~/.copilot/prompts'

            $script:settings.'chat.hookFilesLocations'.PSObject.Properties.Name |
                Should -Contain '~/.copilot/hooks'
        }

        It 'Should merge the repository keybindings' {
            $keybindingPath = Join-Path -Path $script:settingsDirectory -ChildPath 'keybindings.json'

            $keybinding = @(Get-Content -LiteralPath $keybindingPath -Raw | ConvertFrom-Json)

            $keybinding.command | Should -Contain 'workbench.action.test'
        }

        It 'Should link <_> under the Copilot discovery root' -ForEach @('agents', 'instructions', 'skills', 'prompts', 'hooks') {
            $linkPath = Join-Path -Path (Join-Path -Path $script:homePath -ChildPath '.copilot') -ChildPath $_

            Test-Path -LiteralPath $linkPath | Should -BeTrue

            $link = Get-Item -LiteralPath $linkPath -Force

            $link.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint) | Should -BeTrue
        }

        It 'Should create no Copilot CLI home without -IncludeCopilotCliHome' {
            Test-Path -LiteralPath (Join-Path -Path $script:homePath -ChildPath '.copilot-atelier-cli') | Should -BeFalse
            $script:result.CopilotCliHome | Should -BeNullOrEmpty
        }
    }

    Context 'When legacy location settings are present' {
        BeforeAll {
            $script:contentPath = Join-Path -Path $TestDrive -ChildPath 'legacy-content'
            $script:homePath = Join-Path -Path $TestDrive -ChildPath 'legacy-home'
            $script:configPath = Join-Path -Path $TestDrive -ChildPath 'legacy-config'

            Initialize-CustomizationContent -Path $script:contentPath

            $script:original = Enter-Sandbox -HomePath $script:homePath -ConfigPath $script:configPath

            try
            {
                # The VS Code configuration root is platform-specific, so the resolver decides where to seed.
                $settingsDirectory = (
                    InModuleScope -ModuleName $script:moduleName { Get-CopilotAtelierPath }
                ).SettingsDirectory

                New-Item -ItemType Directory -Path $settingsDirectory -Force | Out-Null

                [ordered] @{
                    'chat.agentFilesLocations'        = [ordered] @{
                        '~/OneDrive/CopilotAtelier/Agents' = $true
                        '~/CopilotAtelier/Agents'          = $true
                    }
                    'chat.instructionsFilesLocations' = [ordered] @{
                        '~/CopilotAtelier/Instructions' = $true
                        '~/Other/Instructions'          = $true
                    }
                    'github.copilot.advanced.model'   = 'claude-opus-4.8'
                } |
                    ConvertTo-Json -Depth 5 |
                    Set-Content -LiteralPath (Join-Path -Path $settingsDirectory -ChildPath 'settings.json')

                Install-CopilotAtelier -ContentPath $script:contentPath -SkipCopilotCliEnvironment | Out-Null
            }
            finally
            {
                Exit-Sandbox -Original $script:original
            }

            $script:settings = Get-Content -LiteralPath (Join-Path -Path $settingsDirectory -ChildPath 'settings.json') -Raw |
                ConvertFrom-Json
        }

        It 'Should remove a location map that only held repository entries' {
            $script:settings.PSObject.Properties.Name | Should -Not -Contain 'chat.agentFilesLocations'
        }

        It 'Should remove repository entries but keep unrelated ones' {
            $locationName = @($script:settings.'chat.instructionsFilesLocations'.PSObject.Properties.Name)

            $locationName | Should -Not -Contain '~/CopilotAtelier/Instructions'
            $locationName | Should -Contain '~/Other/Instructions'
        }

        It 'Should remove the inert completions model key' {
            $script:settings.PSObject.Properties.Name | Should -Not -Contain 'github.copilot.advanced.model'
        }
    }

    Context 'When the content path holds no customization directory' {
        It 'Should throw a directed error' {
            $emptyPath = Join-Path -Path $TestDrive -ChildPath 'empty-content'

            New-Item -ItemType Directory -Path $emptyPath -Force | Out-Null

            { Install-CopilotAtelier -ContentPath $emptyPath -SkipCopilotCliEnvironment } |
                Should -Throw -ExpectedMessage "*No customization directory found*"
        }
    }

    Context 'When updating a deployed tree' {
        BeforeEach {
            $script:updateRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
            $script:updateContent = Join-Path $script:updateRoot 'content'
            Initialize-CustomizationContent -Path $script:updateContent
            $script:updateOriginal = Enter-Sandbox -HomePath (Join-Path $script:updateRoot 'home') -ConfigPath (Join-Path $script:updateRoot 'config')
            $script:updateResult = Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment
        }

        AfterEach {
            Exit-Sandbox -Original $script:updateOriginal
        }

        It 'Should select an explicit destination without prompting for either OneDrive account' {
            $consumer = Join-Path $script:updateRoot 'consumer'
            $commercial = Join-Path $script:updateRoot 'commercial'
            New-Item -ItemType Directory -Path $consumer, $commercial -Force | Out-Null
            $env:OneDriveConsumer = $consumer
            $env:OneDriveCommercial = $commercial
            Mock Read-Host -ModuleName CopilotAtelier { throw 'Unexpected account prompt.' }
            $selected = Join-Path $script:updateRoot 'selected'

            $result = Install-CopilotAtelier -ContentPath $script:updateContent -TargetPath $selected -SkipCopilotCliEnvironment

            $result.TargetPath | Should -Be $selected
            Test-Path -LiteralPath (Join-Path $selected '.copilotatelier.json') | Should -BeTrue
            Should -Invoke Read-Host -ModuleName CopilotAtelier -Times 0 -Exactly
        }

        It 'Should reject ambiguous install account selection without reaching Read-Host' {
            $consumer = Join-Path $script:updateRoot 'consumer'
            $commercial = Join-Path $script:updateRoot 'commercial'
            New-Item -ItemType Directory -Path $consumer, $commercial -Force | Out-Null
            $env:OneDriveConsumer = $consumer
            $env:OneDriveCommercial = $commercial
            Mock Read-Host -ModuleName CopilotAtelier { throw 'Unexpected account prompt.' }

            { Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment } |
                Should -Throw -ExpectedMessage '*Specify -TargetPath*'

            Should -Invoke Read-Host -ModuleName CopilotAtelier -Times 0 -Exactly
        }

        It 'Should preview an explicit destination without creating it' {
            $selected = Join-Path $script:updateRoot 'preview-selected'
            Install-CopilotAtelier -ContentPath $script:updateContent -TargetPath $selected -SkipCopilotCliEnvironment -WhatIf | Out-Null
            Test-Path -LiteralPath $selected | Should -BeFalse
        }

        It 'Should preserve user-added files without claiming ownership' {
            $userFile = Join-Path $script:updateResult.TargetPath 'skills/personal.md'
            Set-Content -LiteralPath $userFile -Value 'personal workflow'

            Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment | Out-Null

            Get-Content -LiteralPath $userFile -Raw | Should -Match 'personal workflow'
            $deployment = Get-Content -LiteralPath (Join-Path $script:updateResult.TargetPath '.copilotatelier.json') -Raw | ConvertFrom-Json
            $deployment.Files.Path | Should -Not -Contain 'skills/personal.md'
        }

        It 'Should refuse a changed deployed file before writing settings or other files' {
            $changedFile = Join-Path $script:updateResult.TargetPath 'skills/marker.md'
            Set-Content -LiteralPath $changedFile -Value 'user change'
            $settingsHash = (Get-FileHash -LiteralPath $script:updateResult.SettingsPath).Hash
            $recordPath = Join-Path $script:updateResult.TargetPath '.copilotatelier.json'
            $recordHash = (Get-FileHash -LiteralPath $recordPath).Hash

            { Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment -Force } |
                Should -Throw -ExpectedMessage '*conflict*'

            Get-Content -LiteralPath $changedFile -Raw | Should -Match 'user change'
            (Get-FileHash -LiteralPath $script:updateResult.SettingsPath).Hash | Should -Be $settingsHash
            (Get-FileHash -LiteralPath $recordPath).Hash | Should -Be $recordHash
        }

        It 'Should explicitly repair a modified Owned file without claiming personal files' {
            (Get-Command Install-CopilotAtelier).Parameters.Keys | Should -Contain 'Repair'
            $changedFile = Join-Path $script:updateResult.TargetPath 'skills/marker.md'
            $personalFile = Join-Path $script:updateResult.TargetPath 'skills/personal.md'
            Set-Content -LiteralPath $changedFile -Value 'modified content'
            Set-Content -LiteralPath $personalFile -Value 'personal content'

            Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment -Repair | Out-Null

            (Get-FileHash -LiteralPath $changedFile).Hash |
                Should -Be (Get-FileHash -LiteralPath (Join-Path $script:updateContent 'skills/marker.md')).Hash
            Get-Content -LiteralPath $personalFile -Raw | Should -Match 'personal content'
            $record = Get-Content -LiteralPath (Join-Path $script:updateResult.TargetPath '.copilotatelier.json') -Raw | ConvertFrom-Json
            $record.Files.Path | Should -Not -Contain 'skills/personal.md'
        }

        It 'Should preview repair without changing files or the Deployment record' {
            Set-Content -LiteralPath (Join-Path $script:updateResult.TargetPath 'skills/marker.md') -Value 'modified content'
            $before = @(Get-ChildItem -LiteralPath $script:updateRoot -Recurse -File -Force |
                Get-FileHash | ForEach-Object { "$($_.Path):$($_.Hash)" })

            Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment -Repair -WhatIf | Out-Null

            @(Get-ChildItem -LiteralPath $script:updateRoot -Recurse -File -Force |
                Get-FileHash | ForEach-Object { "$($_.Path):$($_.Hash)" }) | Should -Be $before
        }

        It 'Should refuse repair of an untracked file even with Force' {
            $recordPath = Join-Path $script:updateResult.TargetPath '.copilotatelier.json'
            $record = Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json
            $record.Files = @($record.Files | Where-Object Path -ne 'skills/marker.md')
            $record | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $recordPath
            $personalFile = Join-Path $script:updateResult.TargetPath 'skills/marker.md'
            Set-Content -LiteralPath $personalFile -Value 'untracked content'

            { Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment -Repair -Force } |
                Should -Throw -ExpectedMessage '*untracked*'

            Get-Content -LiteralPath $personalFile -Raw | Should -Match 'untracked content'
        }

        It 'Should not claim matching untracked content during repair' {
            $recordPath = Join-Path $script:updateResult.TargetPath '.copilotatelier.json'
            $record = Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json
            $record.Files = @($record.Files | Where-Object Path -ne 'skills/marker.md')
            $record | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $recordPath

            Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment -Repair | Out-Null

            (Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json).Files.Path |
                Should -Not -Contain 'skills/marker.md'
        }

        It 'Should still detect changes made after repair planning' {
            $changedFile = Join-Path $script:updateResult.TargetPath 'skills/marker.md'
            Set-Content -LiteralPath $changedFile -Value 'modified content'
            Mock -CommandName ConvertFrom-Jsonc -ModuleName CopilotAtelier -MockWith {
                Set-Content -LiteralPath (Join-Path $env:HOME 'CopilotAtelier/skills/marker.md') -Value 'concurrent edit'
                [pscustomobject]@{}
            }

            { Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment -Repair } |
                Should -Throw -ExpectedMessage '*changed during*'

            Get-Content -LiteralPath $changedFile -Raw | Should -Match 'concurrent edit'
        }

        It 'Should not remove a modified retired file during repair' {
            $changedFile = Join-Path $script:updateResult.TargetPath 'skills/marker.md'
            Set-Content -LiteralPath $changedFile -Value 'retain my edit'
            Remove-Item -LiteralPath (Join-Path $script:updateContent 'skills/marker.md')

            { Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment -Repair } |
                Should -Throw -ExpectedMessage '*retired file*local changes*'

            Get-Content -LiteralPath $changedFile -Raw | Should -Match 'retain my edit'
        }

        It 'Should remove only unchanged files retired from the payload' {
            Remove-Item -LiteralPath (Join-Path $script:updateContent 'skills/marker.md')
            $userFile = Join-Path $script:updateResult.TargetPath 'skills/personal.md'
            Set-Content -LiteralPath $userFile -Value 'keep me'

            Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment | Out-Null

            Test-Path -LiteralPath (Join-Path $script:updateResult.TargetPath 'skills/marker.md') | Should -BeFalse
            Test-Path -LiteralPath $userFile | Should -BeTrue
        }

        It 'Should update an unchanged owned file and refresh its hash' {
            Set-Content -LiteralPath (Join-Path $script:updateContent 'skills/marker.md') -Value 'new release'
            Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment | Out-Null

            $destination = Join-Path $script:updateResult.TargetPath 'skills/marker.md'
            Get-Content -LiteralPath $destination -Raw | Should -Match 'new release'
            $record = Get-Content -LiteralPath (Join-Path $script:updateResult.TargetPath '.copilotatelier.json') -Raw | ConvertFrom-Json
            ($record.Files | Where-Object Path -EQ 'skills/marker.md').Sha256 | Should -Be (Get-FileHash -LiteralPath $destination).Hash
        }

        It 'Should preserve an owned file changed after planning' {
            $changedPath = Join-Path $script:updateResult.TargetPath 'skills/marker.md'
            Set-Content -LiteralPath (Join-Path $script:updateContent 'skills/marker.md') -Value 'new release'
            Mock -CommandName ConvertFrom-Jsonc -ModuleName CopilotAtelier -MockWith {
                $destination = Join-Path (Join-Path $env:HOME 'CopilotAtelier') 'skills/marker.md'
                Set-Content -LiteralPath $destination -Value 'concurrent user change'
                [pscustomobject]@{}
            }

            { Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment } |
                Should -Throw -ExpectedMessage '*changed during*'
            Get-Content -LiteralPath $changedPath -Raw | Should -Match 'concurrent user change'
        }

        It 'Should refuse a file blocking a destination directory before any writes' {
            $sourceDirectory = Join-Path $script:updateContent 'skills/blocked'
            New-Item -ItemType Directory -Path $sourceDirectory -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $sourceDirectory 'child.md') -Value 'new payload'
            $blockingFile = Join-Path $script:updateResult.TargetPath 'skills/blocked'
            Set-Content -LiteralPath $blockingFile -Value 'personal content'
            $settingsDirectory = Split-Path -Parent $script:updateResult.SettingsPath
            $backupCount = @(Get-ChildItem -LiteralPath $settingsDirectory -Filter '*.bak').Count

            { Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment } |
                Should -Throw -ExpectedMessage '*Deployment conflict*'

            Get-Content -LiteralPath $blockingFile -Raw | Should -Match 'personal content'
            @(Get-ChildItem -LiteralPath $settingsDirectory -Filter '*.bak').Count | Should -Be $backupCount
        }

        It 'Should support a trusted link above the selected payload root' {
            $aliasPath = Join-Path $TestDrive ('parent-alias-' + [guid]::NewGuid().ToString('N'))
            $linkType = if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) { 'Junction' } else { 'SymbolicLink' }
            New-Item -ItemType $linkType -Path $aliasPath -Target $script:updateRoot | Out-Null
            try
            {
                { Install-CopilotAtelier -ContentPath (Join-Path $aliasPath 'content') -SkipCopilotCliEnvironment } |
                    Should -Not -Throw
            }
            finally
            {
                [IO.Directory]::Delete($aliasPath, $false)
            }
        }

        It 'Should not claim an identical file absent from the Deployment record' {
            $recordPath = Join-Path $script:updateResult.TargetPath '.copilotatelier.json'
            $record = Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json
            $record.Files = @($record.Files | Where-Object Path -NE 'skills/marker.md')
            $record | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $recordPath

            Install-CopilotAtelier -ContentPath $script:updateContent -SkipCopilotCliEnvironment | Out-Null

            $updated = Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json
            $updated.Files.Path | Should -Not -Contain 'skills/marker.md'
            Uninstall-CopilotAtelier -Confirm:$false | Out-Null
            Test-Path -LiteralPath (Join-Path $script:updateResult.TargetPath 'skills/marker.md') | Should -BeTrue
        }

        It 'Should reject source content overlapping the Canonical target' {
            $recordPath = Join-Path $script:updateResult.TargetPath '.copilotatelier.json'
            $before = (Get-FileHash -LiteralPath $recordPath).Hash

            { Install-CopilotAtelier -ContentPath $script:updateResult.TargetPath -SkipCopilotCliEnvironment } |
                Should -Throw -ExpectedMessage '*overlap*'

            (Get-FileHash -LiteralPath $recordPath).Hash | Should -Be $before
            Test-Path -LiteralPath (Join-Path $script:updateResult.TargetPath 'agents/marker.md') | Should -BeTrue
        }

        It 'Should resolve relative content from the current PowerShell location' {
            Set-Content -LiteralPath (Join-Path $script:updateContent 'skills/marker.md') -Value 'relative update'
            Push-Location -LiteralPath $script:updateRoot
            try
            {
                Install-CopilotAtelier -ContentPath './content' -SkipCopilotCliEnvironment | Out-Null
            }
            finally
            {
                Pop-Location
            }

            $destination = Join-Path $script:updateResult.TargetPath 'skills/marker.md'
            Test-Path -LiteralPath $destination -PathType Leaf | Should -BeTrue
            Get-Content -LiteralPath $destination -Raw | Should -Match 'relative update'
        }
    }

    Context 'When previewing with -WhatIf' {
        It 'Should not throw and should not create the canonical target' {
            $whatIfContentPath = Join-Path -Path $TestDrive -ChildPath 'whatif-content'
            $whatIfHomePath = Join-Path -Path $TestDrive -ChildPath 'whatif-home'
            $whatIfConfigPath = Join-Path -Path $TestDrive -ChildPath 'whatif-config'

            Initialize-CustomizationContent -Path $whatIfContentPath

            $original = Enter-Sandbox -HomePath $whatIfHomePath -ConfigPath $whatIfConfigPath

            try
            {
                { Install-CopilotAtelier -ContentPath $whatIfContentPath -SkipCopilotCliEnvironment -WhatIf } |
                    Should -Not -Throw
            }
            finally
            {
                Exit-Sandbox -Original $original
            }

            # A dry run must not touch the file system.
            $targetPath = Join-Path -Path $whatIfHomePath -ChildPath 'CopilotAtelier'

            Test-Path -LiteralPath $targetPath | Should -BeFalse
        }

        It 'Should name the Copilot CLI home it would create without creating it' {
            $whatIfContentPath = Join-Path -Path $TestDrive -ChildPath 'whatif-cli-content'
            $whatIfHomePath = Join-Path -Path $TestDrive -ChildPath 'whatif-cli-home'
            $whatIfConfigPath = Join-Path -Path $TestDrive -ChildPath 'whatif-cli-config'

            Initialize-CustomizationContent -Path $whatIfContentPath
            Add-AdaptedAgentProfile -Path $whatIfContentPath

            $original = Enter-Sandbox -HomePath $whatIfHomePath -ConfigPath $whatIfConfigPath

            try
            {
                $preview = Install-CopilotAtelier -ContentPath $whatIfContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment -WhatIf
            }
            finally
            {
                Exit-Sandbox -Original $original
            }

            $preview.CopilotCliHome | Should -Be (Join-Path -Path $whatIfHomePath -ChildPath '.copilot-atelier-cli')
            Test-Path -LiteralPath $preview.CopilotCliHome | Should -BeFalse
        }
    }

    Context 'When creating the Copilot CLI home' {
        BeforeAll {
            $script:cliContentPath = Join-Path -Path $TestDrive -ChildPath 'cli-content'
            $script:cliHomePath = Join-Path -Path $TestDrive -ChildPath 'cli-home'
            $cliConfigPath = Join-Path -Path $TestDrive -ChildPath 'cli-config'

            Initialize-CustomizationContent -Path $script:cliContentPath
            Add-AdaptedAgentProfile -Path $script:cliContentPath

            $script:copilotHomeBefore = @{
                Process = [System.Environment]::GetEnvironmentVariable('COPILOT_HOME', 'Process')
                User    = [System.Environment]::GetEnvironmentVariable('COPILOT_HOME', 'User')
            }

            $original = Enter-Sandbox -HomePath $script:cliHomePath -ConfigPath $cliConfigPath

            try
            {
                $script:cliResult = Install-CopilotAtelier -ContentPath $script:cliContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment
            }
            finally
            {
                Exit-Sandbox -Original $original
            }

            $script:cliTargetPath = Join-Path -Path $script:cliHomePath -ChildPath 'CopilotAtelier'
            $script:copilotCliHome = Join-Path -Path $script:cliHomePath -ChildPath '.copilot-atelier-cli'
            $script:cliVariant = @(Get-CopilotAtelierClientAdapter -Client 'copilot-cli' -ContentPath $script:cliContentPath)
        }

        It 'Should report the Copilot CLI home' {
            $script:cliResult.CopilotCliHome | Should -Be $script:copilotCliHome
        }

        It 'Should hold in agents only the composed Copilot CLI variants, byte for byte' {
            $agentFile = @(Get-ChildItem -LiteralPath (Join-Path -Path $script:copilotCliHome -ChildPath 'agents') -Force)

            @($agentFile.Name | Sort-Object) | Should -Be @($script:cliVariant.FileName | Sort-Object)

            foreach ($variant in $script:cliVariant)
            {
                (Get-FileHash -LiteralPath (Join-Path -Path $script:copilotCliHome -ChildPath "agents/$($variant.FileName)") -Algorithm SHA256).Hash |
                    Should -Be $variant.ArtifactSha256 -Because $variant.FileName
            }
        }

        It 'Should link <_> to the Canonical target' -ForEach @('instructions', 'hooks', 'skills') {
            $link = Get-Item -LiteralPath (Join-Path -Path $script:copilotCliHome -ChildPath $_) -Force

            $link.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint) | Should -BeTrue
            [System.IO.Path]::GetFullPath([string] @($link.Target)[0]).TrimEnd([char[]] '\/') |
                Should -Be (Join-Path -Path $script:cliTargetPath -ChildPath $_)
        }

        It 'Should put nothing else into the Copilot CLI home than its manifest' {
            $actual = @(Get-ChildItem -LiteralPath $script:copilotCliHome -Force | ForEach-Object -Process { $_.Name } | Sort-Object)
            $expected = @('.copilot-atelier-cli-home.json', 'agents', 'hooks', 'instructions', 'skills' | Sort-Object)

            $actual | Should -Be $expected
        }

        It 'Should write nothing into ~/.copilot itself' {
            $copilotRoot = Join-Path -Path $script:cliHomePath -ChildPath '.copilot'
            $child = @(Get-ChildItem -LiteralPath $copilotRoot -Force)

            @($child | ForEach-Object -Process { $_.Name } | Sort-Object) | Should -Be @('agents', 'hooks', 'instructions', 'prompts', 'skills' | Sort-Object)
            @($child | Where-Object -FilterScript { -not $_.Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint) }) | Should -HaveCount 0
            @(Get-ChildItem -LiteralPath (Join-Path -Path $script:cliTargetPath -ChildPath 'agents') -Force | ForEach-Object -Process { $_.Name } | Sort-Object) |
                Should -Be @(@('marker.md') + @($script:cliVariant.FileName) | Sort-Object)
        }

        It 'Should leave VS Code one software-engineer profile, the shipped one' {
            $settingsText = Get-Content -LiteralPath $script:cliResult.SettingsPath -Raw
            $agentFolder = [System.Collections.Generic.List[string]]::new()
            $agentFolder.Add((Join-Path -Path $script:cliHomePath -ChildPath '.copilot/agents'))
            $location = (ConvertFrom-Json -InputObject $settingsText).'chat.agentFilesLocations'
            if ($location)
            {
                foreach ($entry in $location.PSObject.Properties | Where-Object -Property Value -EQ -Value $true)
                {
                    $agentFolder.Add(($entry.Name -replace '^~', $script:cliHomePath))
                }
            }

            $discovered = @(
                foreach ($folder in $agentFolder)
                {
                    Get-ChildItem -LiteralPath $folder -Filter '*.agent.md' -Force -ErrorAction SilentlyContinue |
                        Where-Object -FilterScript { $_.Name -eq 'software-engineer.agent.md' }
                }
            )

            $discovered | Should -HaveCount 1
            (Get-FileHash -LiteralPath $discovered[0].FullName).Hash |
                Should -Be (Get-FileHash -LiteralPath (Join-Path -Path $script:cliContentPath -ChildPath 'com.github.copilot/agents/software-engineer.agent.md')).Hash
            $settingsText | Should -Not -Match ([regex]::Escape('.copilot-atelier-cli'))
        }

        It 'Should not set COPILOT_HOME' {
            [System.Environment]::GetEnvironmentVariable('COPILOT_HOME', 'Process') | Should -Be $script:copilotHomeBefore.Process
            [System.Environment]::GetEnvironmentVariable('COPILOT_HOME', 'User') | Should -Be $script:copilotHomeBefore.User
        }
    }

    Context 'When the Copilot CLI home exists already' {
        BeforeEach {
            $stickyRoot = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            $script:stickyContentPath = Join-Path -Path $stickyRoot -ChildPath 'content'
            $stickyHomePath = Join-Path -Path $stickyRoot -ChildPath 'home'

            Initialize-CustomizationContent -Path $script:stickyContentPath
            Add-AdaptedAgentProfile -Path $script:stickyContentPath

            $script:stickyCliHome = Join-Path -Path $stickyHomePath -ChildPath '.copilot-atelier-cli'
            $script:stickyVariantPath = Join-Path -Path $script:stickyCliHome -ChildPath 'agents/software-engineer.agent.md'
            $script:stickyOriginal = Enter-Sandbox -HomePath $stickyHomePath -ConfigPath (Join-Path -Path $stickyRoot -ChildPath 'config')
        }

        AfterEach {
            Exit-Sandbox -Original $script:stickyOriginal
        }

        It 'Should refresh the variant on a later installation without the switch' {
            Install-CopilotAtelier -ContentPath $script:stickyContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment | Out-Null
            Add-Content -LiteralPath (Join-Path -Path $script:stickyContentPath -ChildPath 'com.github.copilot/agents/software-engineer.agent.md') -Value 'A line the next release adds.'
            $expected = Get-CopilotAtelierClientAdapter -Name 'software-engineer' -Client 'copilot-cli' -ContentPath $script:stickyContentPath

            $result = Install-CopilotAtelier -ContentPath $script:stickyContentPath -SkipCopilotCliEnvironment

            $result.CopilotCliHome | Should -Be $script:stickyCliHome
            (Get-FileHash -LiteralPath $script:stickyVariantPath -Algorithm SHA256).Hash | Should -Be $expected.ArtifactSha256
            $manifest = Get-Content -LiteralPath (Join-Path -Path $script:stickyCliHome -ChildPath '.copilot-atelier-cli-home.json') -Raw | ConvertFrom-Json
            @($manifest.files | Where-Object -Property path -EQ -Value 'agents/software-engineer.agent.md').sha256 | Should -Be $expected.ArtifactSha256
        }

        It 'Should keep a variant changed in the Copilot CLI home and say so' {
            Install-CopilotAtelier -ContentPath $script:stickyContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment | Out-Null
            Set-Content -LiteralPath $script:stickyVariantPath -Value 'my own variant'

            Install-CopilotAtelier -ContentPath $script:stickyContentPath -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            Get-Content -LiteralPath $script:stickyVariantPath -Raw | Should -Match 'my own variant'
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*software-engineer.agent.md*'
        }

        It 'Should not adopt a variant it did not write there, <Case>' -ForEach @(
            @{ Case = 'with other bytes'; Identical = $false }
            @{ Case = 'even with matching bytes'; Identical = $true }
        ) {
            New-Item -ItemType Directory -Path (Split-Path -Path $script:stickyVariantPath -Parent) -Force | Out-Null
            $foreign = if ($Identical)
            {
                (Get-CopilotAtelierClientAdapter -Name 'software-engineer' -Client 'copilot-cli' -ContentPath $script:stickyContentPath).Content
            }
            else
            {
                'a profile someone else put here'
            }
            [System.IO.File]::WriteAllText($script:stickyVariantPath, $foreign, [System.Text.UTF8Encoding]::new($false))
            $foreignHash = (Get-FileHash -LiteralPath $script:stickyVariantPath -Algorithm SHA256).Hash

            Install-CopilotAtelier -ContentPath $script:stickyContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            (Get-FileHash -LiteralPath $script:stickyVariantPath -Algorithm SHA256).Hash | Should -Be $foreignHash
            $manifest = Get-Content -LiteralPath (Join-Path -Path $script:stickyCliHome -ChildPath '.copilot-atelier-cli-home.json') -Raw | ConvertFrom-Json
            @($manifest.files) | Where-Object -Property path -EQ -Value 'agents/software-engineer.agent.md' | Should -BeNullOrEmpty
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*software-engineer.agent.md*not written by this module*'
        }

        It 'Should own the variant of a first run that stopped before its final manifest' {
            # The filter runs in the module's scope, which sees the process environment but not TestDrive:.
            Mock -CommandName Set-CustomizationLink -ModuleName $script:moduleName -ParameterFilter {
                $LinkPath -like '*.copilot-atelier-cli*' -and $env:COPILOT_ATELIER_TEST_INTERRUPT -eq '1'
            } -MockWith { throw 'interrupted before the final manifest' }

            $env:COPILOT_ATELIER_TEST_INTERRUPT = '1'
            try
            {
                { Install-CopilotAtelier -ContentPath $script:stickyContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment } |
                    Should -Throw -ExpectedMessage '*interrupted before the final manifest*'
            }
            finally
            {
                Remove-Item -LiteralPath Env:COPILOT_ATELIER_TEST_INTERRUPT -ErrorAction SilentlyContinue
            }
            Test-Path -LiteralPath $script:stickyVariantPath -PathType Leaf | Should -BeTrue -Because 'the run stopped after it wrote the variant'

            Install-CopilotAtelier -ContentPath $script:stickyContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -Not -BeLike '*not written by this module*'
            $manifest = Get-Content -LiteralPath (Join-Path -Path $script:stickyCliHome -ChildPath '.copilot-atelier-cli-home.json') -Raw | ConvertFrom-Json
            @($manifest.files | Where-Object -Property path -EQ -Value 'agents/software-engineer.agent.md') | Should -HaveCount 1
            (Get-Item -LiteralPath (Join-Path -Path $script:stickyCliHome -ChildPath 'hooks') -Force).Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint) | Should -BeTrue
        }
    }

    Context 'When the Copilot CLI home is not as this module left it' {
        BeforeEach {
            $driftRoot = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
            $script:driftContentPath = Join-Path -Path $driftRoot -ChildPath 'content'
            $script:driftHomePath = Join-Path -Path $driftRoot -ChildPath 'home'

            Initialize-CustomizationContent -Path $script:driftContentPath
            Add-AdaptedAgentProfile -Path $script:driftContentPath

            $script:driftOriginal = Enter-Sandbox -HomePath $script:driftHomePath -ConfigPath (Join-Path -Path $driftRoot -ChildPath 'config')
            Install-CopilotAtelier -ContentPath $script:driftContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment | Out-Null

            $script:driftTarget = Join-Path -Path $script:driftHomePath -ChildPath 'CopilotAtelier'
            $script:driftCliHome = Join-Path -Path $script:driftHomePath -ChildPath '.copilot-atelier-cli'
            $script:driftManifest = Join-Path -Path $script:driftCliHome -ChildPath '.copilot-atelier-cli-home.json'
            $script:driftVariant = Join-Path -Path $script:driftCliHome -ChildPath 'agents/software-engineer.agent.md'
            $script:driftRecord = Join-Path -Path $script:driftTarget -ChildPath '.copilotatelier.json'
            $script:linkType = if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) { 'Junction' } else { 'SymbolicLink' }

            # A file the next installation deploys, so a skipped home cannot pass for a skipped deployment.
            Set-Content -LiteralPath (Join-Path -Path $script:driftContentPath -ChildPath 'com.github.copilot/rules/later.md') -Value 'deployed later'
        }

        AfterEach {
            Exit-Sandbox -Original $script:driftOriginal
        }

        It 'Should skip a home whose manifest is invalid and still deploy, saying how to recover' {
            Set-Content -LiteralPath $script:driftManifest -Value '{ not json'

            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            Test-Path -LiteralPath (Join-Path -Path $script:driftTarget -ChildPath 'instructions/later.md') -PathType Leaf | Should -BeTrue
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*Copilot CLI home*Fix or remove*'
        }

        It 'Should refuse an invalid manifest before writing anything when the switch is given' {
            Set-Content -LiteralPath $script:driftManifest -Value '{ not json'
            $recordBefore = (Get-FileHash -LiteralPath $script:driftRecord).Hash

            { Install-CopilotAtelier -ContentPath $script:driftContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment } | Should -Throw -ExpectedMessage '*Fix or remove*'

            (Get-FileHash -LiteralPath $script:driftRecord).Hash | Should -Be $recordBefore
            Test-Path -LiteralPath (Join-Path -Path $script:driftTarget -ChildPath 'instructions/later.md') | Should -BeFalse
        }

        It 'Should refuse an agents folder that is a link before writing anything when the switch is given' {
            $elsewhere = New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) -Force
            # Every adapted variant goes, so the agents folder can become a link.
            Get-ChildItem -LiteralPath (Split-Path -Path $script:driftVariant -Parent) -File -Force | Remove-Item -Force
            [System.IO.Directory]::Delete((Split-Path -Path $script:driftVariant -Parent), $false)
            New-Item -ItemType $script:linkType -Path (Split-Path -Path $script:driftVariant -Parent) -Target $elsewhere.FullName | Out-Null
            $recordBefore = (Get-FileHash -LiteralPath $script:driftRecord).Hash

            { Install-CopilotAtelier -ContentPath $script:driftContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment } | Should -Throw -ExpectedMessage '*plain folder*'

            (Get-FileHash -LiteralPath $script:driftRecord).Hash | Should -Be $recordBefore
            @(Get-ChildItem -LiteralPath $elsewhere.FullName -Force) | Should -HaveCount 0
        }

        It 'Should skip a home whose agents folder is a link, without the switch, and still deploy' {
            $elsewhere = New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) -Force
            # Every adapted variant goes, so the agents folder can become a link.
            Get-ChildItem -LiteralPath (Split-Path -Path $script:driftVariant -Parent) -File -Force | Remove-Item -Force
            [System.IO.Directory]::Delete((Split-Path -Path $script:driftVariant -Parent), $false)
            New-Item -ItemType $script:linkType -Path (Split-Path -Path $script:driftVariant -Parent) -Target $elsewhere.FullName | Out-Null

            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            Test-Path -LiteralPath (Join-Path -Path $script:driftTarget -ChildPath 'instructions/later.md') -PathType Leaf | Should -BeTrue
            @(Get-ChildItem -LiteralPath $elsewhere.FullName -Force) | Should -HaveCount 0
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*Copilot CLI home*plain folder*'
        }

        It 'Should skip the home and still deploy, without the switch, when an adapted profile does not compose' {
            <#
                Once the home exists, every installation composes the variants. A
                profile the adapter refuses, here for a block-scalar description,
                costs the home its refresh, not the whole installation.
            #>
            $profilePath = Join-Path -Path $script:driftContentPath -ChildPath 'com.github.copilot/agents/software-engineer.agent.md'
            $refused = [regex]::new('(?m)^description:.*$').Replace([System.IO.File]::ReadAllText($profilePath), "description: >-`n  A description the strict parser refuses.", 1)
            [System.IO.File]::WriteAllText($profilePath, $refused, [System.Text.UTF8Encoding]::new($false))
            $variantBefore = (Get-FileHash -LiteralPath $script:driftVariant -Algorithm SHA256).Hash

            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            Test-Path -LiteralPath (Join-Path -Path $script:driftTarget -ChildPath 'instructions/later.md') -PathType Leaf | Should -BeTrue
            (Get-FileHash -LiteralPath $script:driftVariant -Algorithm SHA256).Hash | Should -Be $variantBefore -Because 'a skipped home keeps the variant it had'
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" |
                Should -BeLike ('*Skipped the Copilot CLI home*' + $script:driftCliHome + '*block scalar*')
        }

        It 'Should refuse an adapted profile that does not compose before writing anything when the switch is given' {
            $profilePath = Join-Path -Path $script:driftContentPath -ChildPath 'com.github.copilot/agents/software-engineer.agent.md'
            $refused = [regex]::new('(?m)^description:.*$').Replace([System.IO.File]::ReadAllText($profilePath), "description: >-`n  A description the strict parser refuses.", 1)
            [System.IO.File]::WriteAllText($profilePath, $refused, [System.Text.UTF8Encoding]::new($false))
            $recordBefore = (Get-FileHash -LiteralPath $script:driftRecord).Hash

            { Install-CopilotAtelier -ContentPath $script:driftContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment } | Should -Throw -ExpectedMessage '*block scalar*'

            (Get-FileHash -LiteralPath $script:driftRecord).Hash | Should -Be $recordBefore
            Test-Path -LiteralPath (Join-Path -Path $script:driftTarget -ChildPath 'instructions/later.md') | Should -BeFalse
        }

        It 'Should keep a link the user put in the home and say so' {
            $ownSkills = New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) -Force
            $skillsLink = Join-Path -Path $script:driftCliHome -ChildPath 'skills'
            [System.IO.Directory]::Delete($skillsLink, $false)
            New-Item -ItemType $script:linkType -Path $skillsLink -Target $ownSkills.FullName | Out-Null

            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            [System.IO.Path]::GetFullPath([string] @((Get-Item -LiteralPath $skillsLink -Force).Target)[0]).TrimEnd([char[]] '\/') | Should -Be $ownSkills.FullName.TrimEnd([char[]] '\/')
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*skills*stays*'
        }

        It 'Should warn about a skills link of the user''s own once, then report it as information until it changes' {
            $skillsLink = Join-Path -Path $script:driftCliHome -ChildPath 'skills'
            [System.IO.Directory]::Delete($skillsLink, $false)
            New-Item -ItemType $script:linkType -Path $skillsLink -Target (New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) -Force).FullName | Out-Null

            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable firstWarning -WarningAction SilentlyContinue | Out-Null
            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable secondWarning -WarningAction SilentlyContinue -InformationVariable secondInformation | Out-Null

            (@($firstWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*skills*stays*'
            (@($secondWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -Not -BeLike '*skills*' -Because 'the same link was reported by the run before'
            (@($secondInformation) | ForEach-Object -Process { "$($_.MessageData)" }) -join "`n" | Should -BeLike '*skills*stays*'

            [System.IO.Directory]::Delete($skillsLink, $false)
            New-Item -ItemType $script:linkType -Path $skillsLink -Target (New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) -Force).FullName | Out-Null
            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable thirdWarning -WarningAction SilentlyContinue | Out-Null

            (@($thirdWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*skills*stays*' -Because 'a link that now points elsewhere is reported again'
        }

        It 'Should warn about a hooks link of the user''s own on every installation, because no hook guards a push there' {
            $hooksLink = Join-Path -Path $script:driftCliHome -ChildPath 'hooks'
            [System.IO.Directory]::Delete($hooksLink, $false)
            New-Item -ItemType $script:linkType -Path $hooksLink -Target (New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) -Force).FullName | Out-Null

            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable firstWarning -WarningAction SilentlyContinue | Out-Null
            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable secondWarning -WarningAction SilentlyContinue | Out-Null

            (@($firstWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*hooks*no hook guards a push*'
            (@($secondWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*hooks*no hook guards a push*'
        }

        It 'Should carry a reported link into the manifest of a run that stops after its intent' {
            $skillsLink = Join-Path -Path $script:driftCliHome -ChildPath 'skills'
            [System.IO.Directory]::Delete($skillsLink, $false)
            New-Item -ItemType $script:linkType -Path $skillsLink -Target (New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) -Force).FullName | Out-Null
            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningAction SilentlyContinue | Out-Null
            $reported = (Get-Content -LiteralPath $script:driftManifest -Raw | ConvertFrom-Json).keptLinks.skills
            $reported | Should -Not -BeNullOrEmpty

            # A new variant makes the run record its intent first; a link it has to create then stops it.
            Add-Content -LiteralPath (Join-Path -Path $script:driftContentPath -ChildPath 'com.github.copilot/agents/software-engineer.agent.md') -Value 'A line the next release adds.'
            [System.IO.Directory]::Delete((Join-Path -Path $script:driftCliHome -ChildPath 'instructions'), $false)
            # The filter runs in the module's scope, which sees the process environment but not TestDrive:.
            Mock -CommandName Set-CustomizationLink -ModuleName $script:moduleName -ParameterFilter {
                $LinkPath -like '*.copilot-atelier-cli*' -and $env:COPILOT_ATELIER_TEST_INTERRUPT -eq '1'
            } -MockWith { throw 'interrupted after the intent manifest' }

            $env:COPILOT_ATELIER_TEST_INTERRUPT = '1'
            try
            {
                Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningAction SilentlyContinue | Out-Null
            }
            finally
            {
                Remove-Item -LiteralPath Env:COPILOT_ATELIER_TEST_INTERRUPT -ErrorAction SilentlyContinue
            }

            $manifest = Get-Content -LiteralPath $script:driftManifest -Raw | ConvertFrom-Json
            @($manifest.files | Where-Object -Property pendingSha256) | Should -HaveCount 1 -Because 'the run stopped after its intent manifest'
            $manifest.keptLinks.skills | Should -BeExactly $reported -Because 'the next run must not warn again about the link it already reported'
        }

        It 'Should keep a link named like a staging file, and what it points at' {
            $outside = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '.md')
            Set-Content -LiteralPath $outside -Value 'a file outside the home'
            $stageLink = Join-Path -Path $script:driftCliHome -ChildPath ('agents/.copilot-atelier-cli-{0}.tmp' -f [guid]::NewGuid().ToString('N'))
            try
            {
                New-Item -ItemType SymbolicLink -Path $stageLink -Target $outside -ErrorAction Stop | Out-Null
            }
            catch
            {
                Set-ItResult -Skipped -Because "this account cannot create a symbolic link: $($_.Exception.Message)"
                return
            }

            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            (Get-Item -LiteralPath $stageLink -Force).Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint) | Should -BeTrue -Because 'only a regular file this module staged is its own'
            Get-Content -LiteralPath $outside -Raw | Should -Match 'outside the home'
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -Not -BeLike '*not refreshed completely*'
        }

        It 'Should name the home when a refusal first appears in the plan made under the lock, with the switch, after the rest has deployed' {
            $global:CopilotAtelierTestHomePlan = InModuleScope -ModuleName $script:moduleName { ${function:Get-CopilotAtelierCliHomePlan} }
            $env:COPILOT_ATELIER_TEST_PLANS = '0'
            # The mock body runs in the module's scope, so its state travels in the process environment and a global.
            Mock -CommandName Get-CopilotAtelierCliHomePlan -ModuleName $script:moduleName -MockWith {
                $env:COPILOT_ATELIER_TEST_PLANS = [string] ([int] $env:COPILOT_ATELIER_TEST_PLANS + 1)
                if ($env:COPILOT_ATELIER_TEST_PLANS -eq '2')
                {
                    throw 'the home became a link'
                }

                & $global:CopilotAtelierTestHomePlan @PesterBoundParameters
            }
            $keybindingsPath = (InModuleScope -ModuleName $script:moduleName { Get-CopilotAtelierPath }).KeybindingsPath
            Remove-Item -LiteralPath $keybindingsPath -Force

            try
            {
                { Install-CopilotAtelier -ContentPath $script:driftContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment } |
                    Should -Throw -ExpectedMessage ('*Copilot CLI home*' + $script:driftCliHome + '*not refreshed completely*the home became a link*')
            }
            finally
            {
                Remove-Variable -Name CopilotAtelierTestHomePlan -Scope Global -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath Env:COPILOT_ATELIER_TEST_PLANS -ErrorAction SilentlyContinue
            }

            Test-Path -LiteralPath (Join-Path -Path $script:driftTarget -ChildPath 'instructions/later.md') -PathType Leaf | Should -BeTrue
            Test-Path -LiteralPath $keybindingsPath -PathType Leaf | Should -BeTrue -Because 'the home is written last, so its refusal skips nothing else'
        }

        It 'Should own a variant that an interrupted run recorded as pending' {
            $manifest = Get-Content -LiteralPath $script:driftManifest -Raw | ConvertFrom-Json
            $written = (Get-FileHash -LiteralPath $script:driftVariant -Algorithm SHA256).Hash.ToLowerInvariant()
            # By path: the manifest lists every adapted variant, sorted by path.
            $entry = @($manifest.files | Where-Object -Property path -EQ -Value 'agents/software-engineer.agent.md')[0]
            $entry | Add-Member -NotePropertyName pendingSha256 -NotePropertyValue $written
            $entry.sha256 = 'b' * 64
            [System.IO.File]::WriteAllText($script:driftManifest, ($manifest | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))
            Add-Content -LiteralPath (Join-Path -Path $script:driftContentPath -ChildPath 'com.github.copilot/agents/software-engineer.agent.md') -Value 'A line the next release adds.'
            $expected = Get-CopilotAtelierClientAdapter -Name 'software-engineer' -Client 'copilot-cli' -ContentPath $script:driftContentPath

            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            (Get-FileHash -LiteralPath $script:driftVariant -Algorithm SHA256).Hash | Should -Be $expected.ArtifactSha256
            $after = @((Get-Content -LiteralPath $script:driftManifest -Raw | ConvertFrom-Json).files | Where-Object -Property path -EQ -Value 'agents/software-engineer.agent.md')
            $after | Should -HaveCount 1
            $after[0].sha256 | Should -Be $expected.ArtifactSha256
            $after[0].PSObject.Properties.Name | Should -Not -Contain 'pendingSha256'
            @($cliWarning) | Should -HaveCount 0
        }

        It 'Should leave a home that links to another Canonical target alone without the switch' {
            $secondTarget = Join-Path -Path $script:driftHomePath -ChildPath 'SecondTarget'

            Install-CopilotAtelier -ContentPath $script:driftContentPath -TargetPath $secondTarget -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            [System.IO.Path]::GetFullPath([string] @((Get-Item -LiteralPath (Join-Path -Path $script:driftCliHome -ChildPath 'hooks') -Force).Target)[0]).TrimEnd([char[]] '\/') |
                Should -Be (Join-Path -Path $script:driftTarget -ChildPath 'hooks')
            (Get-Content -LiteralPath $script:driftManifest -Raw | ConvertFrom-Json).canonicalTarget | Should -Be $script:driftTarget
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*another Canonical target*'
        }

        It 'Should point the home at another Canonical target when the switch is given' {
            $secondTarget = Join-Path -Path $script:driftHomePath -ChildPath 'SecondTarget'

            Install-CopilotAtelier -ContentPath $script:driftContentPath -TargetPath $secondTarget -IncludeCopilotCliHome -SkipCopilotCliEnvironment | Out-Null

            [System.IO.Path]::GetFullPath([string] @((Get-Item -LiteralPath (Join-Path -Path $script:driftCliHome -ChildPath 'hooks') -Force).Target)[0]).TrimEnd([char[]] '\/') |
                Should -Be (Join-Path -Path $secondTarget -ChildPath 'hooks')
            (Get-Content -LiteralPath $script:driftManifest -Raw | ConvertFrom-Json).canonicalTarget | Should -Be $secondTarget
        }

        It 'Should remove a retired variant that is unchanged and keep one that was edited' {
            $retired = Join-Path -Path $script:driftCliHome -ChildPath 'agents/retired.agent.md'
            $edited = Join-Path -Path $script:driftCliHome -ChildPath 'agents/edited.agent.md'
            Set-Content -LiteralPath $retired -Value 'a variant an earlier release composed'
            Set-Content -LiteralPath $edited -Value 'a variant an earlier release composed, then edited'
            $manifest = Get-Content -LiteralPath $script:driftManifest -Raw | ConvertFrom-Json
            $manifest.files = @($manifest.files) + @(
                [pscustomobject] @{ path = 'agents/retired.agent.md'; sha256 = (Get-FileHash -LiteralPath $retired -Algorithm SHA256).Hash.ToLowerInvariant() }
                [pscustomobject] @{ path = 'agents/edited.agent.md'; sha256 = 'c' * 64 }
            )
            [System.IO.File]::WriteAllText($script:driftManifest, ($manifest | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))

            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            Test-Path -LiteralPath $retired | Should -BeFalse
            Test-Path -LiteralPath $edited -PathType Leaf | Should -BeTrue
            $paths = @((Get-Content -LiteralPath $script:driftManifest -Raw | ConvertFrom-Json).files | ForEach-Object -Process { $_.path })
            $paths | Should -Not -Contain 'agents/retired.agent.md'
            $paths | Should -Contain 'agents/edited.agent.md'
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*edited.agent.md*'
        }

        It 'Should keep a variant that is a link, say how to recover, and refresh the rest, <Case>' -ForEach @(
            @{ Case = 'without the switch'; Switch = $false }
            @{ Case = 'with the switch'; Switch = $true }
        ) {
            $outside = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '.md')
            Set-Content -LiteralPath $outside -Value 'a file outside the home'
            $outsideHash = (Get-FileHash -LiteralPath $outside -Algorithm SHA256).Hash
            Remove-Item -LiteralPath $script:driftVariant -Force
            try
            {
                New-Item -ItemType SymbolicLink -Path $script:driftVariant -Target $outside -ErrorAction Stop | Out-Null
            }
            catch
            {
                Set-ItResult -Skipped -Because "this account cannot create a symbolic link: $($_.Exception.Message)"
                return
            }

            Install-CopilotAtelier -ContentPath $script:driftContentPath -IncludeCopilotCliHome:$Switch -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null

            (Get-FileHash -LiteralPath $outside -Algorithm SHA256).Hash | Should -Be $outsideHash
            (Get-Item -LiteralPath $script:driftVariant -Force).Attributes.HasFlag([System.IO.FileAttributes]::ReparsePoint) | Should -BeTrue
            Test-Path -LiteralPath (Join-Path -Path $script:driftTarget -ChildPath 'instructions/later.md') -PathType Leaf | Should -BeTrue
            @((Get-Content -LiteralPath $script:driftManifest -Raw | ConvertFrom-Json).files) | Where-Object -Property path -EQ -Value 'agents/software-engineer.agent.md' |
                Should -BeNullOrEmpty -Because 'the rest of the home is refreshed, and a link is not a file this module wrote'
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*software-engineer.agent.md*is a link*Remove the link*'
        }

        It 'Should remove the staging files an interrupted write left and keep a file that only looks like one' {
            $agentStage = Join-Path -Path $script:driftCliHome -ChildPath ('agents/.copilot-atelier-cli-{0}.tmp' -f [guid]::NewGuid().ToString('N'))
            $homeStage = Join-Path -Path $script:driftCliHome -ChildPath ('.copilot-atelier-cli-{0}.tmp' -f [guid]::NewGuid().ToString('N'))
            $lookalike = Join-Path -Path $script:driftCliHome -ChildPath 'agents/.copilot-atelier-cli-notes.tmp'
            foreach ($file in @($agentStage, $homeStage, $lookalike))
            {
                Set-Content -LiteralPath $file -Value 'half a write'
            }

            Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningAction SilentlyContinue | Out-Null

            Test-Path -LiteralPath $agentStage | Should -BeFalse
            Test-Path -LiteralPath $homeStage | Should -BeFalse
            Test-Path -LiteralPath $lookalike -PathType Leaf | Should -BeTrue -Because 'only the names this module stages under are its own'
        }

        It 'Should finish the installation and say what to do when the home cannot be written, <Case>' -ForEach @(
            @{ Case = 'without the switch'; Switch = $false }
            @{ Case = 'with the switch'; Switch = $true }
        ) {
            # The filter runs in the module's scope, which sees the process environment but not TestDrive:.
            Mock -CommandName Set-CustomizationLink -ModuleName $script:moduleName -ParameterFilter {
                $LinkPath -like '*.copilot-atelier-cli*' -and $env:COPILOT_ATELIER_TEST_INTERRUPT -eq '1'
            } -MockWith { throw 'the link could not be created' }
            [System.IO.Directory]::Delete((Join-Path -Path $script:driftCliHome -ChildPath 'hooks'), $false)
            $keybindingsPath = (InModuleScope -ModuleName $script:moduleName { Get-CopilotAtelierPath }).KeybindingsPath
            Remove-Item -LiteralPath $keybindingsPath -Force
            $expected = '*Copilot CLI home*' + $script:driftCliHome + '*not refreshed completely*the link could not be created*install again*'

            $env:COPILOT_ATELIER_TEST_INTERRUPT = '1'
            try
            {
                if ($Switch)
                {
                    { Install-CopilotAtelier -ContentPath $script:driftContentPath -IncludeCopilotCliHome -SkipCopilotCliEnvironment } | Should -Throw -ExpectedMessage $expected
                }
                else
                {
                    Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null
                    (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike $expected
                }
            }
            finally
            {
                Remove-Item -LiteralPath Env:COPILOT_ATELIER_TEST_INTERRUPT -ErrorAction SilentlyContinue
            }

            Test-Path -LiteralPath (Join-Path -Path $script:driftTarget -ChildPath 'instructions/later.md') -PathType Leaf | Should -BeTrue
            Test-Path -LiteralPath $keybindingsPath -PathType Leaf | Should -BeTrue -Because 'the home is written last, so its failure skips nothing else'
        }

        It 'Should name the variant it could not write when the variant is read-only' {
            if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT)
            {
                Set-ItResult -Skipped -Because 'only on Windows does a read-only file stop the replace'
                return
            }

            # A stale variant the module still owns, as an earlier release leaves it.
            [System.IO.File]::WriteAllText($script:driftVariant, "an earlier release's variant`n", [System.Text.UTF8Encoding]::new($false))
            $manifest = Get-Content -LiteralPath $script:driftManifest -Raw | ConvertFrom-Json
            @($manifest.files | Where-Object -Property path -EQ -Value 'agents/software-engineer.agent.md')[0].sha256 = (Get-FileHash -LiteralPath $script:driftVariant -Algorithm SHA256).Hash.ToLowerInvariant()
            [System.IO.File]::WriteAllText($script:driftManifest, ($manifest | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))
            Set-ItemProperty -LiteralPath $script:driftVariant -Name IsReadOnly -Value $true
            try
            {
                Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null
            }
            finally
            {
                Set-ItemProperty -LiteralPath $script:driftVariant -Name IsReadOnly -Value $false
            }

            Test-Path -LiteralPath (Join-Path -Path $script:driftTarget -ChildPath 'instructions/later.md') -PathType Leaf | Should -BeTrue
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike ('*not refreshed completely*' + $script:driftVariant + '*')
        }

        It 'Should plan the home again under the lock and keep a link the user made after the first plan' {
            $skillsLink = Join-Path -Path $script:driftCliHome -ChildPath 'skills'
            [System.IO.Directory]::Delete($skillsLink, $false)
            $ownSkills = New-Item -ItemType Directory -Path (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))) -Force
            $global:CopilotAtelierTestHomePlan = InModuleScope -ModuleName $script:moduleName { ${function:Get-CopilotAtelierCliHomePlan} }
            $env:COPILOT_ATELIER_TEST_RACE = '{0}|{1}|{2}' -f $skillsLink, $ownSkills.FullName, $script:linkType
            # The mock body runs in the module's scope, so its state travels in the process environment and a global.
            Mock -CommandName Get-CopilotAtelierCliHomePlan -ModuleName $script:moduleName -MockWith {
                $plan = & $global:CopilotAtelierTestHomePlan @PesterBoundParameters
                if ($env:COPILOT_ATELIER_TEST_RACE)
                {
                    $linkPath, $linkTarget, $itemType = $env:COPILOT_ATELIER_TEST_RACE.Split('|')
                    Remove-Item -LiteralPath Env:COPILOT_ATELIER_TEST_RACE
                    $null = New-Item -ItemType $itemType -Path $linkPath -Target $linkTarget
                }

                $plan
            }

            try
            {
                Install-CopilotAtelier -ContentPath $script:driftContentPath -SkipCopilotCliEnvironment -WarningVariable cliWarning -WarningAction SilentlyContinue | Out-Null
            }
            finally
            {
                Remove-Variable -Name CopilotAtelierTestHomePlan -Scope Global -ErrorAction SilentlyContinue
                Remove-Item -LiteralPath Env:COPILOT_ATELIER_TEST_RACE -ErrorAction SilentlyContinue
            }

            [System.IO.Path]::GetFullPath([string] @((Get-Item -LiteralPath $skillsLink -Force).Target)[0]).TrimEnd([char[]] '\/') |
                Should -Be $ownSkills.FullName.TrimEnd([char[]] '\/') -Because 'the plan made under the lock sees the link, and the first plan did not'
            (@($cliWarning) | ForEach-Object -Process { $_.Message }) -join "`n" | Should -BeLike '*skills*stays*'
        }
    }

    Context 'When the loaded module is a preview' {
        BeforeAll {
            $script:previewContentPath = Join-Path -Path $TestDrive -ChildPath 'preview-content'
            $script:previewHomePath = Join-Path -Path $TestDrive -ChildPath 'preview-home'
            $previewConfigPath = Join-Path -Path $TestDrive -ChildPath 'preview-config'

            Initialize-CustomizationContent -Path $script:previewContentPath

            Mock -CommandName Get-CopilotAtelierModuleVersion -ModuleName $script:moduleName -MockWith { '9.8.7-preview0042' }

            $original = Enter-Sandbox -HomePath $script:previewHomePath -ConfigPath $previewConfigPath

            try
            {
                $script:previewResult = Install-CopilotAtelier -ContentPath $script:previewContentPath -SkipCopilotCliEnvironment -WarningVariable previewWarning -WarningAction SilentlyContinue
                $script:previewWarning = @($previewWarning)
            }
            finally
            {
                Exit-Sandbox -Original $original
            }
        }

        It 'Should record the version with its prerelease label' {
            $deployment = Get-Content -LiteralPath (Join-Path -Path $script:previewHomePath -ChildPath 'CopilotAtelier/.copilotatelier.json') -Raw |
                ConvertFrom-Json

            $deployment.Version | Should -BeExactly '9.8.7-preview0042'
            $script:previewResult.Version | Should -BeExactly '9.8.7-preview0042'
        }

        It 'Should not warn about a git working tree where there is none' {
            ($script:previewWarning.Message -join "`n") | Should -Not -BeLike '*git working tree*'
        }
    }

    Context 'When the Canonical target is also a git working tree' {
        BeforeAll {
            $cloneContentPath = Join-Path -Path $TestDrive -ChildPath 'clone-content'
            $script:cloneHomePath = Join-Path -Path $TestDrive -ChildPath 'clone-home'
            $cloneConfigPath = Join-Path -Path $TestDrive -ChildPath 'clone-config'

            Initialize-CustomizationContent -Path $cloneContentPath

            # A repository clone that sits where the Canonical target is resolved.
            New-Item -ItemType Directory -Path (Join-Path -Path $script:cloneHomePath -ChildPath 'CopilotAtelier/.git') -Force | Out-Null

            $original = Enter-Sandbox -HomePath $script:cloneHomePath -ConfigPath $cloneConfigPath

            try
            {
                Install-CopilotAtelier -ContentPath $cloneContentPath -SkipCopilotCliEnvironment -WarningVariable cloneWarning -WarningAction SilentlyContinue | Out-Null
                $script:cloneWarning = @($cloneWarning)
            }
            finally
            {
                Exit-Sandbox -Original $original
            }
        }

        It 'Should warn that only the Customization folders are deployed there' {
            $warning = @($script:cloneWarning | Where-Object -FilterScript { $_.Message -like '*git working tree*' })

            $warning.Count | Should -Be 1
            $warning[0].Message | Should -BeLike '*CHANGELOG.md*.memory-bank*'
            $warning[0].Message | Should -BeLike '*Deployment conflict*'
        }

        It 'Should still deploy the Customizations' {
            Test-Path -LiteralPath (Join-Path -Path $script:cloneHomePath -ChildPath 'CopilotAtelier/agents/marker.md') -PathType Leaf |
                Should -BeTrue
        }
    }

    <#
        COPILOT_ALLOW_ALL pre-approves every tool call of every Copilot CLI that
        starts with it. The fake environment of the file's BeforeAll stands in
        for the module's one reader and writer of it.
    #>
    Context 'When choosing whether the Copilot CLI asks before a tool call' {
        BeforeAll {
            $script:approvalContentPath = Join-Path -Path $TestDrive -ChildPath 'approval-content'
            Initialize-CustomizationContent -Path $script:approvalContentPath
            $script:removeCommand = "[Environment]::SetEnvironmentVariable('COPILOT_ALLOW_ALL', [NullString]::Value, 'User')"

            # Installs into a profile of its own and returns what the installation said.
            function Invoke-ApprovalInstallation
            {
                param
                (
                    [System.Collections.Hashtable] $Parameter = @{},
                    [System.String] $HomePath = (Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N')))
                )

                $original = Enter-Sandbox -HomePath $HomePath -ConfigPath (Join-Path -Path $HomePath -ChildPath '.config')
                try
                {
                    $null = Install-CopilotAtelier -ContentPath $script:approvalContentPath @Parameter -WarningVariable warning -WarningAction SilentlyContinue -InformationVariable information -InformationAction SilentlyContinue
                }
                finally
                {
                    Exit-Sandbox -Original $original
                }

                [pscustomobject] @{
                    Deployed    = Test-Path -LiteralPath (Join-Path -Path $HomePath -ChildPath 'CopilotAtelier/.copilotatelier.json') -PathType Leaf
                    Warning     = @($warning | ForEach-Object -Process { $_.Message }) -join "`n"
                    Information = @($information | ForEach-Object -Process { [string] $_.MessageData }) -join "`n"
                }
            }
        }

        It 'Should change nothing by default when COPILOT_ALLOW_ALL is <Case>' -ForEach @(
            @{ Case = 'not set'; Value = $null }
            @{ Case = 'on'; Value = '1' }
            @{ Case = 'explicitly off'; Value = '0' }
        ) {
            Reset-FakeEnvironment -User $Value -Process $Value

            $result = Invoke-ApprovalInstallation

            $result.Deployed | Should -BeTrue
            $script:fakeEnvironment.User | Should -Be $Value
            $script:fakeEnvironment.Process | Should -Be $Value
            Should -Invoke -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName $script:moduleName -ParameterFilter { $PesterBoundParameters.ContainsKey('Value') } -Times 0 -Exactly -Scope It
        }

        It 'Should leave COPILOT_ALLOW_ALL <Shown> on, and warn what it does and how to remove it' -ForEach @(
            @{ Shown = 'true'; Value = 'true'; TrustsDirectory = $true }
            @{ Shown = '1'; Value = '1'; TrustsDirectory = $false }
            @{ Shown = 'yes'; Value = 'yes'; TrustsDirectory = $false }
            @{ Shown = 'on'; Value = 'on'; TrustsDirectory = $false }
            @{ Shown = 'y'; Value = 'y'; TrustsDirectory = $false }
            @{ Shown = 'TRUE'; Value = 'TRUE'; TrustsDirectory = $false }
            @{ Shown = 'Yes'; Value = 'Yes'; TrustsDirectory = $false }
            @{ Shown = 'ON between spaces'; Value = ' ON '; TrustsDirectory = $false }
            @{ Shown = 'true between spaces'; Value = ' true '; TrustsDirectory = $false }
        ) {
            Reset-FakeEnvironment -User $Value -Process $null

            $result = Invoke-ApprovalInstallation

            $script:fakeEnvironment.User | Should -BeExactly $Value
            Should -Invoke -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName $script:moduleName -ParameterFilter { $PesterBoundParameters.ContainsKey('Value') } -Times 0 -Exactly -Scope It
            $result.Warning | Should -Match ("COPILOT_ALLOW_ALL is '{0}' at User scope" -f [regex]::Escape($Value))
            $result.Warning | Should -Match 'runs every tool call without asking'
            $result.Warning | Should -Match ([regex]::Escape($script:removeCommand))
            $result.Warning -match 'trusts the working directory' | Should -Be $TrustsDirectory -Because 'only exactly true also trusts the working directory'
        }

        It 'Should not warn when COPILOT_ALLOW_ALL is <Shown>, which the Copilot CLI reads as off' -ForEach @(
            @{ Shown = 'false'; Value = 'false' }
            @{ Shown = '0'; Value = '0' }
            @{ Shown = 'no'; Value = 'no' }
            @{ Shown = 'off'; Value = 'off' }
            @{ Shown = 'n'; Value = 'n' }
            @{ Shown = 'OFF between spaces'; Value = ' OFF ' }
            @{ Shown = 'empty'; Value = '' }
        ) {
            Reset-FakeEnvironment -User $Value -Process $null

            $result = Invoke-ApprovalInstallation

            $script:fakeEnvironment.User | Should -BeExactly $Value
            $result.Warning | Should -Not -Match 'COPILOT_ALLOW_ALL'
            Should -Invoke -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName $script:moduleName -ParameterFilter { $PesterBoundParameters.ContainsKey('Value') } -Times 0 -Exactly -Scope It
        }

        It 'Should turn COPILOT_ALLOW_ALL on for the user and this session with -AllowAllCopilotCliTools, and say so' {
            Reset-FakeEnvironment -User $null -Process $null

            $result = Invoke-ApprovalInstallation -Parameter @{ AllowAllCopilotCliTools = $true }

            $result.Deployed | Should -BeTrue
            $script:fakeEnvironment.User | Should -BeExactly '1'
            $script:fakeEnvironment.Process | Should -BeExactly '1'
            $result.Information | Should -Match 'Turned on COPILOT_ALLOW_ALL=1 at User scope'
            $result.Information | Should -Match 'runs every tool call without asking'
            $result.Information | Should -Match ([regex]::Escape($script:removeCommand))
            $result.Warning | Should -Not -Match 'COPILOT_ALLOW_ALL' -Because 'the switch asked for it'
        }

        It 'Should name the change and write nothing with -AllowAllCopilotCliTools under -WhatIf' {
            Reset-FakeEnvironment -User '0' -Process $null
            $transcript = Join-Path -Path $TestDrive -ChildPath ('whatif-{0}.txt' -f [guid]::NewGuid().ToString('N'))

            Start-Transcript -LiteralPath $transcript | Out-Null
            try
            {
                $null = Invoke-ApprovalInstallation -Parameter @{ AllowAllCopilotCliTools = $true; WhatIf = $true }
            }
            finally
            {
                Stop-Transcript | Out-Null
            }

            ((Get-Content -LiteralPath $transcript -Raw) -replace '\r?\n', '') | Should -BeLike '*What if:*COPILOT_ALLOW_ALL*'
            $script:fakeEnvironment.User | Should -BeExactly '0'
            $script:fakeEnvironment.Process | Should -BeNullOrEmpty
            Should -Invoke -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName $script:moduleName -ParameterFilter { $PesterBoundParameters.ContainsKey('Value') } -Times 0 -Exactly -Scope It
        }

        It 'Should read 1 <Case> as the Copilot CLI does: <Reading>' -ForEach @(
            @{ Case = 'after a byte-order mark'; CodePoint = 0xFEFF; Before = $true; Reading = 'invalid, not on'; On = $false }
            @{ Case = 'before a zero-width space'; CodePoint = 0x200B; Before = $false; Reading = 'invalid, not on'; On = $false }
            @{ Case = 'before a no-break space'; CodePoint = 0x00A0; Before = $false; Reading = 'on'; On = $true }
        ) {
            # Built here rather than in the row, which a skipped run writes into the test result XML.
            $value = if ($Before) { [string] [char] $CodePoint + '1' } else { '1' + [string] [char] $CodePoint }
            Reset-FakeEnvironment -User $value -Process $null

            $result = Invoke-ApprovalInstallation

            $result.Warning -match 'COPILOT_ALLOW_ALL' | Should -Be $On -Because 'Copilot CLI 1.0.125 trims Unicode white space only and refuses to start with any other unknown value'
        }

        It 'Should keep an existing true as it is with -AllowAllCopilotCliTools' {
            Reset-FakeEnvironment -User 'true' -Process $null

            $result = Invoke-ApprovalInstallation -Parameter @{ AllowAllCopilotCliTools = $true }

            $script:fakeEnvironment.User | Should -BeExactly 'true'
            $script:fakeEnvironment.Process | Should -BeExactly 'true' -Because 'this session matches a new shell'
            Should -Invoke -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName $script:moduleName -ParameterFilter { $Scope -eq 'User' -and $PesterBoundParameters.ContainsKey('Value') } -Times 0 -Exactly -Scope It
            $result.Information | Should -Match "COPILOT_ALLOW_ALL is already 'true' at User scope; left as it is"
        }

        It 'Should name the value it replaces with -AllowAllCopilotCliTools when it was <Shown>' -ForEach @(
            @{ Shown = 'explicitly off'; Value = '0' }
            @{ Shown = 'one the Copilot CLI refuses to start with'; Value = 'maybe' }
        ) {
            Reset-FakeEnvironment -User $Value -Process $Value

            $result = Invoke-ApprovalInstallation -Parameter @{ AllowAllCopilotCliTools = $true }

            $script:fakeEnvironment.User | Should -BeExactly '1'
            $script:fakeEnvironment.Process | Should -BeExactly '1'
            $result.Information | Should -Match ("Turned on COPILOT_ALLOW_ALL=1 at User scope, replacing '{0}'" -f [regex]::Escape($Value))
        }

        It 'Should neither read nor change COPILOT_ALLOW_ALL with -SkipCopilotCliEnvironment alone' {
            Reset-FakeEnvironment -User '1' -Process $null

            $result = Invoke-ApprovalInstallation -Parameter @{ SkipCopilotCliEnvironment = $true }

            $result.Deployed | Should -BeTrue
            $result.Warning | Should -Not -Match 'COPILOT_ALLOW_ALL'
            Should -Invoke -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName $script:moduleName -Times 0 -Exactly -Scope It
        }

        It 'Should refuse -AllowAllCopilotCliTools with -SkipCopilotCliEnvironment before anything is written' {
            Reset-FakeEnvironment -User $null -Process $null
            $homePath = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))

            { Invoke-ApprovalInstallation -HomePath $homePath -Parameter @{ AllowAllCopilotCliTools = $true; SkipCopilotCliEnvironment = $true } } |
                Should -Throw -ExpectedMessage '*-AllowAllCopilotCliTools*-SkipCopilotCliEnvironment*'

            Test-Path -LiteralPath (Join-Path -Path $homePath -ChildPath 'CopilotAtelier') | Should -BeFalse
            Test-Path -LiteralPath (Join-Path -Path $homePath -ChildPath '.copilot') | Should -BeFalse
            Should -Invoke -CommandName Invoke-CopilotAtelierEnvironmentVariable -ModuleName $script:moduleName -Times 0 -Exactly -Scope It
        }

        It 'Should say that only this PowerShell session changed on a system without a User scope' {
            Reset-FakeEnvironment -User $null -Process $null -NoUserScope

            $result = Invoke-ApprovalInstallation -Parameter @{ AllowAllCopilotCliTools = $true }

            $script:fakeEnvironment.Process | Should -BeExactly '1'
            $script:fakeEnvironment.User | Should -BeNullOrEmpty
            $result.Warning | Should -Match 'COPILOT_ALLOW_ALL is on for this PowerShell session only'
            $result.Warning | Should -Match 'no User-scope'
            $result.Information | Should -Not -Match 'at User scope'
        }
    }
}
