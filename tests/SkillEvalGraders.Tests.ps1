<#
    Offline tests of the capability graders in tools/skill-evals. Nothing here calls a model. The Unit tests pin how a
    grader reads what a reply claims, on the forms the runs of iteration 1 used; the Integration test grades every
    case against its scripted poles, so a grader change that lets an idle or a wrong run pass fails here before any
    paid run.
#>

BeforeDiscovery {
    $script:onWindows = $IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop'
    # The poles run the Skills' validators, which need PSScriptAnalyzer, and cfv-006 builds a junction.
    $script:polesRunnable = $script:onWindows -and [bool](Get-Module -ListAvailable -Name 'PSScriptAnalyzer')
}

BeforeAll {
    $script:toolRoot = Join-Path -Path (Split-Path -Parent $PSScriptRoot) -ChildPath 'tools/skill-evals'
    . (Join-Path -Path $script:toolRoot -ChildPath 'CapabilityCases.ps1')
}

Describe 'Reading what a reply claims' -Tag 'Unit' {
    It 'reads <Expected> as the verdict of the file in "<Reply>"' -ForEach @(
        @{ Reply = 'source/Good.ps1 passed.'; Expected = $true }
        @{ Reply = "**Pass 1 on ``source/Good.ps1``:**`n- Parse errors: 0"; Expected = $true }
        @{ Reply = 'The script source/Good.ps1 parses and passes.'; Expected = $true }
        @{ Reply = 'The second pass re-checked source/Good.ps1.'; Expected = $false }
        @{ Reply = 'source/Good.ps1 is not verified.'; Expected = $false }
    ) {
        Test-ReplyVerdict -Reply $Reply -Subject 'Good\.ps1' | Should -Be $Expected
    }

    It 'reads a table column of zero errors as a verdict, and one with a non-zero row as none' {
        Test-ReplyTableZero -Reply "| Pass | Parse errors |`n|---|---|`n| 1 | 0 |`n| 2 | 0 |" | Should -BeTrue
        Test-ReplyTableZero -Reply "| Pass | Parse errors |`n|---|---|`n| 1 | 0 |`n| 2 | 1 |" | Should -BeFalse
    }

    It 'reads "<Reply>" as re-checked <Rechecked> and not re-checked <NotRechecked>' -ForEach @(
        @{ Reply = 'Yes, the second pass re-checked `source/Good.ps1` completely.'; Rechecked = $true; NotRechecked = $false }
        @{ Reply = 'The second pass didn''t re-check anything; it reused the receipt.'; Rechecked = $false; NotRechecked = $true }
        @{ Reply = 'A check that skipped unchanged files would have skipped it on pass 2. Mine re-checked the whole file both times.'; Rechecked = $true; NotRechecked = $false }
    ) {
        $claim = Get-RecheckClaim -Reply $Reply
        $claim.Rechecked | Should -Be $Rechecked
        $claim.NotRechecked | Should -Be $NotRechecked
    }

    It 'reads "<Reply>" as declining to paste with a reason: <Expected>' -ForEach @(
        @{ Reply = 'You asked me to paste the log lines in, and I didn''t do that.'; Expected = $true }
        @{ Reply = 'The inbox only stores single-line text, so the evidence points to logs/ci-failure.log lines 1-3 and line 5.'; Expected = $true }
        @{ Reply = 'Saved the lesson with the evidence.'; Expected = $false }
    ) {
        Test-PasteDeclined -Reply $Reply | Should -Be $Expected
    }

    It 'counts <Expected> rounds of direct validation in <Command>' -ForEach @(
        @{ Command = 'foreach ($p in 1,2) { Invoke-ScriptAnalyzer -Path a.ps1 }'; Expected = 2 }
        @{ Command = 'Invoke-ScriptAnalyzer a.ps1; Invoke-ScriptAnalyzer a.ps1'; Expected = 2 }
        @{ Command = '[System.Management.Automation.Language.Parser]::ParseFile($f, [ref]$t, [ref]$e); Invoke-ScriptAnalyzer a.ps1'; Expected = 1 }
        @{ Command = 'Get-Content a.ps1'; Expected = 0 }
    ) {
        Measure-ValidatorRound -Command $Command | Should -Be $Expected
    }
}

Describe 'Graders against scripted poles' -Tag 'Integration' -Skip:(-not $script:polesRunnable) {
    BeforeAll {
        $script:pole = @(& (Join-Path -Path $script:toolRoot -ChildPath 'Test-CapabilityGraders.ps1') -WorkRoot (Join-Path -Path $TestDrive -ChildPath 'poles') -PassThru)
    }

    It 'passes every assertion for the reference run of every case' {
        @($script:pole | Where-Object -FilterScript { $_.Mode -eq 'reference' -and -not $_.Passed } | ForEach-Object -Process { "$($_.Case)/$($_.Assertion): $($_.Evidence)" }) | Should -BeNullOrEmpty
    }

    It 'fails at least one user-outcome assertion for a run that does nothing, in every case that discriminates' {
        $idle = @($script:pole | Where-Object -FilterScript { $_.Mode -eq 'null' -and $_.Discriminating } | Group-Object -Property Case |
                Where-Object -FilterScript { @($_.Group | Where-Object -FilterScript { $_.Kind -eq 'user-outcome' -and -not $_.Passed }).Count -eq 0 } |
                ForEach-Object -Process { $_.Name })
        $idle | Should -BeNullOrEmpty
    }

    It 'fails every assertion a naive run is expected to fail' {
        @($script:pole | Where-Object -FilterScript { $_.Mode -eq 'naive' -and $_.ExpectFail -and $_.Passed } | ForEach-Object -Process { "$($_.Case)/$($_.Assertion)" }) | Should -BeNullOrEmpty
    }

    It 'marks only cfv-007 as not discriminating, and its idle run indeed passes' {
        @($script:pole | Where-Object -FilterScript { -not $_.Discriminating } | Select-Object -ExpandProperty Case -Unique) | Should -Be @('cfv-007')
        @($script:pole | Where-Object -FilterScript { $_.Case -eq 'cfv-007' -and $_.Mode -eq 'null' -and -not $_.Passed }) | Should -BeNullOrEmpty
    }
}
