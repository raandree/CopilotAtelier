BeforeAll {
    $script:projectPath = Convert-Path -LiteralPath (Join-Path $PSScriptRoot '../../..')
    . (Join-Path $script:projectPath 'tests/Helpers/DeploymentProfile.ps1')
    Import-CopilotAtelierTestModule -ProjectPath $script:projectPath
}

<#
    No case writes the User scope: on Windows that is the real user's
    environment, so its one write line runs in no test, by design. The cases
    use a variable of their own in the process scope, and on Linux and macOS
    the User scope, which .NET does not keep there.
#>
Describe 'Invoke-CopilotAtelierEnvironmentVariable' -Tag 'Unit' {
    BeforeEach {
        $script:variableName = 'COPILOT_ATELIER_TEST_' + [guid]::NewGuid().ToString('N')
    }

    AfterEach {
        [System.Environment]::SetEnvironmentVariable($script:variableName, [NullString]::Value, 'Process')
    }

    It 'Should write a variable of this process, say that it wrote it, and read it back' {
        $written = InModuleScope CopilotAtelier -Parameters @{ Name = $script:variableName } {
            param ($Name)
            Invoke-CopilotAtelierEnvironmentVariable -Name $Name -Scope Process -Value 'probe value'
        }
        $read = InModuleScope CopilotAtelier -Parameters @{ Name = $script:variableName } {
            param ($Name)
            Invoke-CopilotAtelierEnvironmentVariable -Name $Name -Scope Process
        }

        $written | Should -BeOfType ([System.Boolean])
        $written | Should -Be $true
        $read | Should -BeExactly 'probe value'
        [System.Environment]::GetEnvironmentVariable($script:variableName, 'Process') | Should -BeExactly 'probe value'
    }

    It 'Should neither write nor read the User scope on a system other than Windows' -Skip:([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) {
        $written = InModuleScope CopilotAtelier -Parameters @{ Name = $script:variableName } {
            param ($Name)
            Invoke-CopilotAtelierEnvironmentVariable -Name $Name -Scope User -Value 'probe value'
        }
        $read = InModuleScope CopilotAtelier -Parameters @{ Name = $script:variableName } {
            param ($Name)
            Invoke-CopilotAtelierEnvironmentVariable -Name $Name -Scope User
        }

        $written | Should -BeOfType ([System.Boolean])
        $written | Should -Be $false -Because '.NET keeps no User-scope variables there, so nothing persists'
        $read | Should -BeNullOrEmpty
        [System.Environment]::GetEnvironmentVariable($script:variableName, 'Process') | Should -BeNullOrEmpty -Because 'a User-scope write must not fall back to this process'
    }
}
