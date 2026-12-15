#requires -Version 7.0
<#
.SYNOPSIS
    Aggregates graded capability runs per Skill, case, and arm, and writes the agent-evals artifacts.

.DESCRIPTION
    Outside the repository: <WorkspaceRoot>/<skill>-workspace/iteration-<n>/ with one folder per case and arm
    (grading.json over every run, timing.json) and benchmark.json. With -WriteRepoArtifacts, also writes into
    skills/<skill>/evals/ of the repository: grading.<case>.json for the with-skill arm (every run's assertions, reply
    text removed), benchmark.json for both arms, and a provenance sidecar beside each. The without-skill arm is never
    written as a grading file there, because the Skill health report would count it as a run of the Skill's own body.
#>
[CmdletBinding()]
param(
    # The run folders Invoke-CapabilityRun.ps1 wrote.
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $OutRoot,

    # Where the agent-evals workspace copy goes; refused inside the repository.
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $WorkspaceRoot,

    [Parameter()]
    [ValidateRange(1, 100)]
    [int] $Iteration = 1,

    # Prefix of every runId written into a provenance sidecar.
    [Parameter()]
    [ValidatePattern('^[a-z0-9][a-z0-9-]*$')]
    [string] $RunIdPrefix = 'skill-evals',

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string] $Model = 'claude-opus-5.5',

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string] $Runner = 'ShellPilot 0.4.0-preview0016, Invoke-Shp, one process per run',

    [Parameter()]
    [ValidateRange(1, 100)]
    [int] $K = 5,

    [Parameter()]
    [switch] $WriteRepoArtifacts
)

$ErrorActionPreference = 'Stop'
. (Join-Path -Path $PSScriptRoot -ChildPath 'CapabilityCases.ps1')
$Repo = Get-SkillEvalRepositoryRoot
$OutRoot = (Resolve-Path -LiteralPath $OutRoot).ProviderPath
$WorkspaceRoot = Assert-SkillEvalOutsideRepository -Path $WorkspaceRoot

$scriptPattern = @{
    'reviewed-learning-inbox' = '(?i)((Add|Get|Remove)-LearningCandidate|Set-LearningCandidateStatus|New-LearningPromotionProposal|Invoke-LearningPromotion)\.ps1|skills[\\/]+reviewed-learning-inbox[\\/]+scripts'
    'changed-file-validation' = '(?i)(Add-ChangedFile|Invoke-ChangedFileValidation|Get-ChangedFileBatch|Clear-ChangedFileBatch)\.ps1|skills[\\/]+changed-file-validation[\\/]+scripts'
}

function Get-Stat {
    param([double[]] $Value)
    $v = @($Value)
    if ($v.Count -eq 0) { return [ordered]@{ mean = $null; stddev = $null } }
    $mean = ($v | Measure-Object -Average).Average
    $var = if ($v.Count -gt 1) { (($v | ForEach-Object { ($_ - $mean) * ($_ - $mean) }) | Measure-Object -Sum).Sum / ($v.Count - 1) } else { 0 }
    [ordered]@{ mean = [math]::Round($mean, 4); stddev = [math]::Round([math]::Sqrt($var), 4) }
}

function ConvertTo-SafeEvidence {
    param([string] $Text, [string] $RunRoot)
    if ($Text -match '^(turn 2 )?reply excerpt') { return 'The reply was matched against this assertion''s pattern; replies stay outside the repository.' }
    $Text = $Text.Replace($RunRoot, '<run>').Replace($RunRoot.Replace('\', '/'), '<run>')
    $Text = $Text.Replace($OutRoot, '<out>').Replace($OutRoot.Replace('\', '/'), '<out>')
    # Any other absolute path names this machine's folders, not the evidence.
    $Text -replace '[A-Za-z]:[\\/][^;,]*', '<local path>'
}

$rows = foreach ($done in Get-ChildItem -LiteralPath $OutRoot -Recurse -Filter 'done.json' -File) {
    $runRoot = $done.DirectoryName
    $grading = Get-Content -LiteralPath (Join-Path $runRoot 'grading.json') -Raw | ConvertFrom-Json -Depth 10
    $result = Get-Content -LiteralPath (Join-Path $runRoot 'result.json') -Raw | ConvertFrom-Json -Depth 20
    $case = $Cases | Where-Object { $_.Id -eq $result.caseId }
    $commands = @()
    $toolLog = Join-Path $runRoot 'toolcalls.jsonl'
    if (Test-Path -LiteralPath $toolLog) {
        $commands = foreach ($line in [System.IO.File]::ReadAllLines($toolLog)) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $e = $line | ConvertFrom-Json -Depth 10
            # Only executed commands count as using the Skill's scripts; a search for a name does not.
            if ($e.tool -eq 'run_command') { try { [string](($e.arguments | ConvertFrom-Json).command) } catch { [string]$e.arguments } }
        }
    }
    $assertions = @($grading.assertion_results)
    $user = @($assertions | Where-Object { $_.kind -eq 'user-outcome' })
    [pscustomobject]@{
        Skill        = $result.skill
        Case         = $result.caseId
        Arm          = $result.arm
        Run          = [int]$result.run
        RunRoot      = $runRoot
        Assertions   = $assertions
        Passed       = @($assertions | Where-Object { -not $_.passed }).Count -eq 0
        UserPassed   = @($user | Where-Object { -not $_.passed }).Count -eq 0
        # Null for a case with no case-expected assertion, so compliance counts only the runs it applies to.
        CompliancePassed = if (@($assertions | Where-Object { $_.kind -eq 'case-expected' }).Count -eq 0) { $null } else { @($assertions | Where-Object { $_.kind -eq 'case-expected' -and -not $_.passed }).Count -eq 0 }
        AssertRate   = [double]$grading.summary.pass_rate
        Tokens       = [double]$result.totalTokens
        Seconds      = [double]$result.durationMs / 1000
        Cost         = [double]$result.costUSD
        SkillLoaded  = @($result.skillsUsed) -contains $result.skill
        ScriptUse    = @($commands | Where-Object { $_ -match $scriptPattern[$result.skill] }).Count -gt 0
        NonStop      = @($result.finishReasons | Where-Object { $_ -ne 'stop' }).Count
        FinishedUtc  = [datetime]::Parse($result.finishedUtc, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AdjustToUniversal)
    }
}

$graderSha = (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'CapabilityCases.ps1') -Algorithm SHA256).Hash.ToLowerInvariant()
$gradedUtc = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
$exclusionReason = 'A run that does nothing passes every assertion of this case, so it cannot tell a good run from an idle one.'

# The Skill's scripts as the runs used them: their manifest in the repository, and whether the installed copy the runs
# reached through $HOME/.copilot/skills holds the same bytes.
function Get-ScriptBinding {
    param([string] $Skill)
    $source = Join-Path $Repo "skills\$Skill\scripts"
    $installed = Join-Path ([System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::UserProfile)) ".copilot\skills\$Skill\scripts"
    $entry = @(Get-ChildItem -LiteralPath $source -Recurse -File | Sort-Object FullName | ForEach-Object {
            $relative = [System.IO.Path]::GetRelativePath($source, $_.FullName).Replace('\', '/')
            $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
            $copy = Join-Path $installed $relative
            [pscustomobject]@{ Path = $relative; Sha256 = $hash; InstalledMatches = (Test-Path -LiteralPath $copy) -and (Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash.ToLowerInvariant() -eq $hash }
        })
    $manifest = ($entry | ForEach-Object { "$($_.Sha256)  $($_.Path)" }) -join "`n"
    [ordered]@{
        manifestSha256          = [System.Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([System.Text.Encoding]::UTF8.GetBytes($manifest))).ToLowerInvariant()
        files                   = $entry.Count
        installedCopyMatches    = @($entry | Where-Object { -not $_.InstalledMatches }).Count -eq 0
        installedCopyCheckedUtc = $gradedUtc
    }
}

function Get-ArmStat {
    param([object[]] $Run)
    $r = @($Run)
    [ordered]@{
        runs                     = $r.Count
        user_outcome_passed_runs = @($r | Where-Object UserPassed).Count
        pass_at_k                = (@($r | Where-Object UserPassed).Count -gt 0)
        pass_hat_k               = ($r.Count -gt 0 -and @($r | Where-Object UserPassed).Count -eq $r.Count)
        compliance_runs          = @($r | Where-Object { $null -ne $_.CompliancePassed }).Count
        compliance_passed_runs   = @($r | Where-Object { $_.CompliancePassed -eq $true }).Count
        all_passed_runs          = @($r | Where-Object Passed).Count
        skill_loaded_runs        = @($r | Where-Object SkillLoaded).Count
        skill_script_runs        = @($r | Where-Object ScriptUse).Count
        tokens                   = Get-Stat ($r | ForEach-Object Tokens)
        time_seconds             = Get-Stat ($r | ForEach-Object Seconds)
        cost_usd                 = [math]::Round((($r | Measure-Object Cost -Sum).Sum), 4)
    }
}

$summary = foreach ($skill in 'reviewed-learning-inbox', 'changed-file-validation') {
    $skillRows = @($rows | Where-Object Skill -eq $skill)
    if ($skillRows.Count -eq 0) { continue }
    $skillSha = (Get-FileHash -LiteralPath (Join-Path $Repo "skills\$skill\SKILL.md") -Algorithm SHA256).Hash.ToLowerInvariant()
    $scripts = Get-ScriptBinding -Skill $skill
    $iterationRoot = Join-Path $WorkspaceRoot "$skill-workspace\iteration-$Iteration"
    $null = New-Item -ItemType Directory -Path $iterationRoot -Force

    # Cases without a run, such as one authored after the iteration ran, are left out.
    $skillCases = @($Cases | Where-Object { $_.Skill -eq $skill -and @($skillRows | Where-Object Case -eq $_.Id).Count -gt 0 })
    $caseStats = foreach ($case in $skillCases) {
        $discriminating = -not ($case.Contains('Discriminating') -and -not $case.Discriminating)
        $entry = [ordered]@{ eval_id = $case.Id; discriminating = $discriminating; in_headline = $discriminating }
        foreach ($arm in 'with_skill', 'without_skill') {
            $r = @($skillRows | Where-Object { $_.Case -eq $case.Id -and $_.Arm -eq $arm } | Sort-Object Run)
            if ($r.Count -ne $K) { Write-Warning "$($case.Id) $arm has $($r.Count) runs where k is $K." }
            $stat = Get-ArmStat -Run $r
            $perAssertion = [ordered]@{}
            foreach ($id in @($r | ForEach-Object { $_.Assertions } | ForEach-Object { $_.id } | Select-Object -Unique)) {
                $perAssertion[$id] = @($r | ForEach-Object { $_.Assertions } | Where-Object { $_.id -eq $id -and $_.passed }).Count
            }
            $stat['assertion_passes'] = $perAssertion
            $entry[$arm] = $stat

            # Workspace copy in the agent-evals layout, outside the repository.
            $armDir = Join-Path $iterationRoot "$($case.Id)\$arm"
            $null = New-Item -ItemType Directory -Path $armDir -Force
            $all = foreach ($run in $r) { foreach ($a in $run.Assertions) { [ordered]@{ id = $a.id; kind = $a.kind; text = "run $($run.Run): $($a.text)"; passed = [bool]$a.passed; evidence = [string]$a.evidence } } }
            $p = @($all | Where-Object { $_.passed }).Count
            [ordered]@{ eval_id = $case.Id; arm = $arm; executed = $true; runs = $r.Count; assertion_results = @($all); summary = [ordered]@{ passed = $p; failed = @($all).Count - $p; total = @($all).Count; pass_rate = [math]::Round($p / [math]::Max(1, @($all).Count), 4) } } |
                ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $armDir 'grading.json') -Encoding utf8NoBOM
            [ordered]@{ total_tokens = $stat.tokens.mean; duration_ms = if ($null -ne $stat.time_seconds.mean) { [math]::Round($stat.time_seconds.mean * 1000) } else { $null }; runs = @($r | ForEach-Object { [ordered]@{ run = $_.Run; total_tokens = $_.Tokens; duration_ms = [math]::Round($_.Seconds * 1000); folder = $_.RunRoot } }) } |
                ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $armDir 'timing.json') -Encoding utf8NoBOM

            if ($WriteRepoArtifacts -and $arm -eq 'with_skill' -and $r.Count -gt 0) {
                $evalDir = Join-Path $Repo "skills\$skill\evals"
                $safe = foreach ($run in $r) { foreach ($a in $run.Assertions) { [ordered]@{ id = $a.id; kind = $a.kind; text = "run $($run.Run): $($a.text)"; passed = [bool]$a.passed; evidence = (ConvertTo-SafeEvidence -Text ([string]$a.evidence) -RunRoot $run.RunRoot) } } }
                $sp = @($safe | Where-Object { $_.passed }).Count
                $gradingDocument = [ordered]@{
                    eval_id             = $case.Id
                    arm                 = 'with_skill'
                    executed            = $true
                    evidence_class      = 'executed'
                    discriminating      = $discriminating
                    model               = $Model
                    grader_version      = 2
                    runs                = $r.Count
                    run_passed          = @($r | ForEach-Object { [bool]$_.Passed })
                    user_outcome_passed = @($r | ForEach-Object { [bool]$_.UserPassed })
                    pass_at_k           = $stat.pass_at_k
                    pass_hat_k          = $stat.pass_hat_k
                    assertion_results   = @($safe)
                    summary             = [ordered]@{ passed = $sp; failed = @($safe).Count - $sp; total = @($safe).Count; pass_rate = [math]::Round($sp / [math]::Max(1, @($safe).Count), 4) }
                }
                if (-not $discriminating) { $gradingDocument['note'] = $exclusionReason + ' It stays out of the benchmark headline.' }
                Write-SkillEvalJson -Path (Join-Path $evalDir "grading.$($case.Id).json") -InputObject $gradingDocument -Depth 6
                Write-SkillEvalJson -Path (Join-Path $evalDir "grading.$($case.Id).provenance.json") -InputObject ([ordered]@{
                        schemaVersion = 1
                        skillName     = $skill
                        skillSha256   = $skillSha
                        runId         = "$RunIdPrefix-iteration-$Iteration-$($case.Id)-with-skill"
                        completedUtc  = ($r | Sort-Object FinishedUtc | Select-Object -Last 1).FinishedUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
                        gradedUtc     = $gradedUtc
                        graderVersion = 2
                        graderSha256  = $graderSha
                        executed      = $true
                        evidenceClass = 'executed'
                        arm           = 'with_skill'
                        model         = $Model
                        runs          = $r.Count
                        runner        = $Runner
                        scripts       = $scripts
                        catalogue     = 'All shipped Skills offered by name and description, as one-line description copies; bodies byte-identical to the hashed SKILL.md'
                        transcripts   = 'Kept outside the repository'
                    })
            }
        }
        $entry['tokens_delta'] = if ($null -ne $entry.with_skill.tokens.mean -and $null -ne $entry.without_skill.tokens.mean) { [math]::Round($entry.with_skill.tokens.mean - $entry.without_skill.tokens.mean, 0) } else { $null }
        [pscustomobject]$entry
    }

    $headlineCases = @($caseStats | Where-Object in_headline | ForEach-Object eval_id)
    $armSummary = [ordered]@{}
    foreach ($arm in 'with_skill', 'without_skill') {
        $r = @($skillRows | Where-Object { $_.Arm -eq $arm -and $_.Case -in $headlineCases })
        $armSummary[$arm] = [ordered]@{
            pass_rate    = Get-Stat ($r | ForEach-Object AssertRate)
            time_seconds = Get-Stat ($r | ForEach-Object Seconds)
            tokens       = Get-Stat ($r | ForEach-Object Tokens)
            runs         = $r.Count
            user_outcome = [ordered]@{
                passed_runs      = @($r | Where-Object UserPassed).Count
                run_pass_rate    = if ($r.Count) { [math]::Round(@($r | Where-Object UserPassed).Count / $r.Count, 4) } else { $null }
                cases            = $headlineCases.Count
                cases_pass_at_k  = @($caseStats | Where-Object { $_.in_headline -and $_.$arm.pass_at_k }).Count
                cases_pass_hat_k = @($caseStats | Where-Object { $_.in_headline -and $_.$arm.pass_hat_k }).Count
            }
            compliance   = [ordered]@{
                runs          = @($r | Where-Object { $null -ne $_.CompliancePassed }).Count
                passed_runs   = @($r | Where-Object { $_.CompliancePassed -eq $true }).Count
                run_pass_rate = if (@($r | Where-Object { $null -ne $_.CompliancePassed }).Count) { [math]::Round(@($r | Where-Object { $_.CompliancePassed -eq $true }).Count / @($r | Where-Object { $null -ne $_.CompliancePassed }).Count, 4) } else { $null }
            }
            cost_usd     = [math]::Round((($r | Measure-Object Cost -Sum).Sum), 4)
        }
    }
    $delta = [ordered]@{
        pass_rate                  = [math]::Round($armSummary.with_skill.pass_rate.mean - $armSummary.without_skill.pass_rate.mean, 4)
        time_seconds               = [math]::Round($armSummary.with_skill.time_seconds.mean - $armSummary.without_skill.time_seconds.mean, 2)
        tokens                     = [math]::Round($armSummary.with_skill.tokens.mean - $armSummary.without_skill.tokens.mean, 0)
        user_outcome_run_pass_rate = [math]::Round($armSummary.with_skill.user_outcome.run_pass_rate - $armSummary.without_skill.user_outcome.run_pass_rate, 4)
        compliance_run_pass_rate   = [math]::Round($armSummary.with_skill.compliance.run_pass_rate - $armSummary.without_skill.compliance.run_pass_rate, 4)
    }
    $benchmark = [ordered]@{
        skill_name     = $skill
        executed       = $true
        evidence_class = 'executed'
        iteration      = $Iteration
        grader_version = 2
        model          = $Model
        k              = $K
        run_summary    = [ordered]@{ with_skill = $armSummary.with_skill; without_skill = $armSummary.without_skill; delta = $delta }
        excluded_cases = @($caseStats | Where-Object { -not $_.in_headline } | ForEach-Object { [ordered]@{ eval_id = $_.eval_id; reason = $exclusionReason } })
        notes          = 'The headline is user_outcome: a run passes when every user-outcome assertion passes, and pass_at_k and pass_hat_k count cases with at least one such run and with all k. compliance counts, among the runs of cases that have case-expected assertions, those that pass all of them; such an assertion restates what the authored case expects the Skill to do; a run without the Skill can pass it. pass_rate is the mean per-run share of passed assertions of both kinds. run_summary covers the cases in the headline; per_case covers every case that ran, with tokens_delta per case. Tokens are prompt plus completion tokens summed over every round trip of a run. The graders of version 2 were revised after the runs were read, so this iteration is not a held-out measurement of them.'
        # Not "cases": the Skill health report reads a top-level cases array as authored harness cases.
        per_case       = @($caseStats)
    }
    $benchmark | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $iterationRoot 'benchmark.json') -Encoding utf8NoBOM

    if ($WriteRepoArtifacts) {
        $evalDir = Join-Path $Repo "skills\$skill\evals"
        Write-SkillEvalJson -Path (Join-Path $evalDir 'benchmark.json') -InputObject $benchmark -Depth 8
        Write-SkillEvalJson -Path (Join-Path $evalDir 'benchmark.provenance.json') -InputObject ([ordered]@{
                schemaVersion = 1
                skillName     = $skill
                skillSha256   = $skillSha
                runId         = "$RunIdPrefix-iteration-$Iteration-benchmark"
                completedUtc  = ($skillRows | Sort-Object FinishedUtc | Select-Object -Last 1).FinishedUtc.ToString('yyyy-MM-ddTHH:mm:ssZ')
                gradedUtc     = $gradedUtc
                graderVersion = 2
                graderSha256  = $graderSha
                executed      = $true
                evidenceClass = 'executed'
                arms          = @('with_skill', 'without_skill')
                model         = $Model
                runs          = $skillRows.Count
                runner        = $Runner
                scripts       = $scripts
                transcripts   = 'Kept outside the repository'
            })
    }

    [pscustomobject]@{ Skill = $skill; Benchmark = $benchmark }
}

foreach ($s in $summary) {
    Write-Host "=== $($s.Skill)  (headline cases: $(@($s.Benchmark.per_case | Where-Object in_headline).Count); excluded: $((@($s.Benchmark.excluded_cases) | ForEach-Object { $_.eval_id }) -join ', '))"
    $rs = $s.Benchmark.run_summary
    foreach ($arm in 'with_skill', 'without_skill') {
        $a = $rs[$arm]
        Write-Host ("{0,-14} runs {1,3}  user-outcome {2}/{1} (pass@k {3}/{4}, pass^k {5}/{4})  compliance {6}/{11}  assertion pass {7:P1}  tokens {8:N0}  {9:N1}s  {10:N2} USD" -f $arm, $a.runs, $a.user_outcome.passed_runs, $a.user_outcome.cases_pass_at_k, $a.user_outcome.cases, $a.user_outcome.cases_pass_hat_k, $a.compliance.passed_runs, $a.pass_rate.mean, $a.tokens.mean, $a.time_seconds.mean, $a.cost_usd, $a.compliance.runs)
    }
    $d = $rs.delta
    Write-Host ("delta          user-outcome {0:+0%;-0%}  compliance {1:+0%;-0%}  assertion pass {2:+0.0%;-0.0%}  tokens {3:+#,0;-#,0}  time {4:+0.0;-0.0}s" -f $d.user_outcome_run_pass_rate, $d.compliance_run_pass_rate, $d.pass_rate, $d.tokens, $d.time_seconds)
    foreach ($c in $s.Benchmark.per_case) {
        $w = $c.with_skill; $o = $c.without_skill
        Write-Host ("  {0,-34} user-outcome {1}/{2} | {3}/{4}  compliance {5}/{11} | {6}/{12}  tokens {7:N0} | {8:N0} ({9:+#,0;-#,0}){10}" -f $c.eval_id, $w.user_outcome_passed_runs, $w.runs, $o.user_outcome_passed_runs, $o.runs, $w.compliance_passed_runs, $o.compliance_passed_runs, $w.tokens.mean, $o.tokens.mean, $c.tokens_delta, $(if ($c.in_headline) { '' } else { '  [excluded]' }), $w.compliance_runs, $o.compliance_runs)
    }
}