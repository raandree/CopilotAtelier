BeforeAll {
    $script:projectPath = Convert-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')
    . (Join-Path $script:projectPath 'tests/Helpers/DeploymentProfile.ps1')
    Import-CopilotAtelierTestModule -ProjectPath $script:projectPath

    $script:owner = 'CopilotAtelier/Install-CopilotAtelier'
    $script:hash = 'a' * 64

    function script:Read-TestManifest
    {
        param ([string] $Text)

        $homePath = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $homePath -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $homePath '.copilot-atelier-cli-home.json'), $Text, [System.Text.UTF8Encoding]::new($false))

        InModuleScope CopilotAtelier -Parameters @{ HomePath = $homePath } {
            param ($HomePath)
            Get-CopilotAtelierCliHomeManifest -Path $HomePath
        }
    }
}

Describe 'Get-CopilotAtelierCliHomeManifest' -Tag 'Unit' {
    It 'Should return nothing for a home without a manifest' {
        $homePath = Join-Path $TestDrive 'empty-home'
        New-Item -ItemType Directory -Path $homePath -Force | Out-Null

        InModuleScope CopilotAtelier -Parameters @{ HomePath = $homePath } {
            param ($HomePath)
            Get-CopilotAtelierCliHomeManifest -Path $HomePath
        } | Should -BeNullOrEmpty
    }

    It 'Should read a valid manifest with a pending hash' {
        $target = Join-Path $TestDrive 'Target'
        $text = [ordered] @{
            schema          = 1
            owner           = $script:owner
            canonicalTarget = $target + [System.IO.Path]::DirectorySeparatorChar
            files           = @([ordered] @{ path = 'agents/software-engineer.agent.md'; sha256 = $script:hash; pendingSha256 = 'b' * 64 })
        } | ConvertTo-Json -Depth 5

        $manifest = Read-TestManifest -Text $text

        $manifest.files | Should -HaveCount 1
        $manifest.files[0].sha256 | Should -BeExactly $script:hash
        $manifest.files[0].pendingSha256 | Should -BeExactly ('b' * 64)
        $manifest.canonicalTarget | Should -BeExactly $target -Because 'the target is compared as a full path without a trailing separator'
    }

    It 'Should keep only the kept links it can read, <Case>' -ForEach @(
        @{ Case = 'an instructions or skills link with its reason as text'; Kept = [ordered] @{ skills = "links to 'X'"; hooks = "links to 'Y'"; instructions = 7 }; Expected = @('skills') }
        @{ Case = 'none when they are not an object'; Kept = 'skills'; Expected = @() }
    ) {
        $text = [ordered] @{
            schema          = 1
            owner           = $script:owner
            canonicalTarget = Join-Path $TestDrive 'Target'
            files           = @()
            keptLinks       = $Kept
        } | ConvertTo-Json -Depth 5

        $manifest = Read-TestManifest -Text $text

        @($manifest.keptLinks.Keys) | Should -Be $Expected -Because 'a hooks link is warned about every time, and an entry this cannot read is dropped, so its warning comes again'
    }

    It 'Should refuse <Case> and say why' -ForEach @(
        @{ Case = 'a top-level array'; Text = '[{"schema":1}]'; Message = '*is not a JSON object*' }
        @{ Case = 'text that is not JSON'; Text = '{ "schema": 1, '; Message = '*is not valid JSON*' }
        @{ Case = 'a schema written as text'; Text = '{"schema":"1","owner":"CopilotAtelier/Install-CopilotAtelier","files":[]}'; Message = '*declares schema*' }
        @{ Case = 'another schema'; Text = '{"schema":2,"owner":"CopilotAtelier/Install-CopilotAtelier","files":[]}'; Message = '*declares schema*' }
        @{ Case = 'another owner'; Text = '{"schema":1,"owner":"someone","files":[]}'; Message = '*names the owner*' }
        @{ Case = 'an owner written as an array'; Text = '{"schema":1,"owner":["CopilotAtelier/Install-CopilotAtelier"],"files":[]}'; Message = '*names the owner*' }
        @{ Case = 'no files list'; Text = '{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier"}'; Message = '*has no files list*' }
        @{ Case = 'a files list that is null'; Text = '{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier","files":null}'; Message = '*has no files list*' }
        @{ Case = 'files that are not an array'; Text = '{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier","files":{}}'; Message = '*does not list its files as an array*' }
        @{ Case = 'a path outside the agents folder'; Text = ('{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier","files":[{"path":"../outside.md","sha256":"' + ('a' * 64) + '"}]}'); Message = '*not an agents/<name>.agent.md path*' }
        @{ Case = 'an upper-case hash'; Text = ('{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier","files":[{"path":"agents/x.agent.md","sha256":"' + ('A' * 64) + '"}]}'); Message = '*not an agents/<name>.agent.md path with a lowercase SHA-256*' }
        @{ Case = 'a malformed pending hash'; Text = ('{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier","files":[{"path":"agents/x.agent.md","sha256":"' + ('a' * 64) + '","pendingSha256":"xyz"}]}'); Message = '*pending SHA-256*' }
        @{ Case = 'a path listed twice'; Text = ('{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier","files":[{"path":"agents/x.agent.md","sha256":"' + ('a' * 64) + '"},{"path":"agents/x.agent.md","sha256":"' + ('a' * 64) + '"}]}'); Message = '*more than once*' }
        @{ Case = 'no Canonical target'; Text = '{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier","files":[]}'; Message = '*does not name the Canonical target it serves as a full path*' }
        @{ Case = 'a relative Canonical target'; Text = '{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier","canonicalTarget":"CopilotAtelier","files":[]}'; Message = '*does not name the Canonical target it serves as a full path*' }
        @{ Case = 'a Canonical target relative to a drive''s current folder'; Text = '{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier","canonicalTarget":"C:CopilotAtelier","files":[]}'; Message = '*does not name the Canonical target it serves as a full path*' }
        @{ Case = 'a Canonical target relative to the current drive'; Text = '{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier","canonicalTarget":"\\CopilotAtelier","files":[]}'; Message = '*does not name the Canonical target it serves as a full path*' }
        @{ Case = 'a Canonical target written as an array'; Text = '{"schema":1,"owner":"CopilotAtelier/Install-CopilotAtelier","canonicalTarget":["/x"],"files":[]}'; Message = '*does not name the Canonical target it serves as a full path*' }
    ) {
        { Read-TestManifest -Text $Text } | Should -Throw -ExpectedMessage $Message
        { Read-TestManifest -Text $Text } | Should -Throw -ExpectedMessage '*Fix or remove*'
    }
}
