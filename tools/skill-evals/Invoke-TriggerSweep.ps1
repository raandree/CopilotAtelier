#requires -Version 7.0
<#
.SYNOPSIS
    Runs run-trigger-evals.ps1 Execute then Grade for the Skills the capability harness evaluates, against one judge
    model, each in a fresh work directory outside the repository, and writes a per-reply selection table.

.DESCRIPTION
    Execute calls the judge model once per query and repetition and is paid; -GradeOnly reads earlier replies.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $Model,

    # Where each Skill's trigger work directory goes; refused inside the repository.
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $Root,

    [Parameter()]
    [ValidateRange(1, 10)]
    [int] $Repetitions = 3,

    [Parameter()]
    [switch] $GradeOnly
)

$ErrorActionPreference = 'Stop'
. (Join-Path -Path $PSScriptRoot -ChildPath 'SkillEvalCommon.ps1')
$Repo = Get-SkillEvalRepositoryRoot
$Root = Assert-SkillEvalOutsideRepository -Path $Root
$harness = Join-Path $Repo 'skills\agent-evals\scripts\run-trigger-evals.ps1'
$summary = foreach ($skill in 'reviewed-learning-inbox', 'changed-file-validation') {
    $workDir = Join-Path $Root "$skill\$Model"
    $queryFile = Join-Path $Repo "skills\agent-evals\assets\trigger-queries.$skill.json"
    $started = [datetime]::UtcNow

    if (-not $GradeOnly) {
        Write-Host "=== Execute $skill on $Model -> $workDir"
        & $harness -Mode Execute -QueryFile $queryFile -TargetSkill $skill -SkillRoot (Join-Path $Repo 'skills') `
            -WorkDir $workDir -Repetitions $Repetitions -Model $Model -Dispatch Batch -ThrottleLimit 4 *>&1 |
            ForEach-Object { Write-Host "  $_" }
    }

    Write-Host "=== Grade $skill on $Model"
    & $harness -Mode Grade -QueryFile $queryFile -TargetSkill $skill -WorkDir $workDir -Repetitions $Repetitions *>&1 |
        ForEach-Object { Write-Host "  $_" }
    $gradeExit = $LASTEXITCODE

    $queries = Get-Content -LiteralPath $queryFile -Raw | ConvertFrom-Json
    $rows = foreach ($q in $queries) {
        $selected = foreach ($rep in 1..$Repetitions) {
            $out = Join-Path $workDir "$($q.id).rep$rep.out.txt"
            if (-not (Test-Path -LiteralPath $out)) { '<missing>'; continue }
            $text = [System.IO.File]::ReadAllText($out).Trim()
            $m = [regex]::Match($text, '\A(?i:SELECTED):[ \t]*(?<sel>[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*)\z')
            if ($m.Success) { $m.Groups['sel'].Value } elseif ($text.Length -eq 0) { '<empty>' } else { '<invalid>' }
        }
        [pscustomobject]@{
            Skill         = $skill
            Id            = $q.id
            Split         = $q.split
            ShouldTrigger = [bool]$q.should_trigger
            Selected      = @($selected)
            Hits          = @($selected | Where-Object { $_ -eq $skill }).Count
        }
    }

    [pscustomobject]@{
        Skill       = $skill
        Model       = $Model
        WorkDir     = $workDir
        GradeExit   = $gradeExit
        StartedUtc  = $started.ToString('yyyy-MM-ddTHH:mm:ssZ')
        FinishedUtc = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
        Rows        = @($rows)
    }
}

$summaryPath = Join-Path $Root "summary.$Model.json"
$summary | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $summaryPath -Encoding utf8NoBOM
Write-Host "Summary written to $summaryPath"
foreach ($s in $summary) {
    Write-Host "--- $($s.Skill) ($($s.Model)) grade exit $($s.GradeExit)"
    $s.Rows | ForEach-Object { Write-Host ('  {0,-7} {1,-10} trig={2,-5} hits={3}/{4} selected={5}' -f $_.Id, $_.Split, $_.ShouldTrigger, $_.Hits, $Repetitions, ($_.Selected -join ',')) }
}
