#requires -Version 7.0
<#
.SYNOPSIS
    Dispatches paid capability runs in rounds, several processes at a time, under a total spending cap.

.DESCRIPTION
    Each round runs every selected case in every selected arm, ThrottleLimit processes at a time, through
    Invoke-CapabilityRun.ps1. A run whose done.json exists is skipped, so the dispatcher resumes after a stop.

    -MaxTotalUSD is a hard ceiling: before starting a run, the dispatcher adds what finished runs cost, the full
    per-run budget of every run still in flight, and the full per-run budget of any run that ended without recording
    its cost, and it starts the run only when that sum plus one more per-run budget stays within the cap.

.EXAMPLE
    ./Start-CapabilityBatch.ps1 -OutRoot $env:TEMP/skill-evals/iteration-2 -CatalogueRoot $env:TEMP/skill-evals/catalogue -MaxTotalUSD 25 -AcknowledgeHostAccess
#>
[CmdletBinding()]
param(
    [Parameter()]
    [string[]] $CaseId,

    [Parameter()]
    [ValidateRange(1, 100)]
    [int[]] $Round = 1..5,

    [Parameter()]
    [ValidateSet('with_skill', 'without_skill')]
    [string[]] $Arm = @('with_skill', 'without_skill'),

    [Parameter()]
    [ValidateRange(1, 16)]
    [int] $ThrottleLimit = 4,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $OutRoot,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $CatalogueRoot,

    # The most this dispatch may spend, earlier spend under OutRoot included.
    [Parameter(Mandatory)]
    [ValidateRange(0.1, 1000)]
    [double] $MaxTotalUSD,

    # Spend outside OutRoot to count against the cap, such as trigger sweeps run for the same evaluation.
    [Parameter()]
    [ValidateRange(0, 1000)]
    [double] $SpentBeforeUSD = 0,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string] $Model = 'claude-opus-5.5',

    [Parameter()]
    [ValidateRange(0.1, 20)]
    [double] $MaxBudgetUSD = 3.0,

    [Parameter()]
    [ValidateRange(1, 120)]
    [int] $RunTimeoutMinutes = 25,

    # Confirms that each run gives a model-driven agent this account's privileges behind a pattern guard.
    [Parameter()]
    [switch] $AcknowledgeHostAccess
)

$ErrorActionPreference = 'Stop'
. (Join-Path -Path $PSScriptRoot -ChildPath 'CapabilityCases.ps1')
if (-not $AcknowledgeHostAccess) {
    throw 'Each run gives a model-driven agent a shell and file tools under this account, behind a pattern guard that is not a sandbox. Pass -AcknowledgeHostAccess to dispatch, ideally under a dedicated low-privilege account.'
}
$refusal = Get-SkillEvalHostRefusal -Elevated:(Test-SkillEvalElevated)
if ($refusal) { throw $refusal }
$OutRoot = Assert-SkillEvalOutsideRepository -Path $OutRoot
$CatalogueRoot = Assert-SkillEvalOutsideRepository -Path $CatalogueRoot
$runner = Join-Path -Path $PSScriptRoot -ChildPath 'Invoke-CapabilityRun.ps1'
$logDir = Join-Path $OutRoot 'logs'
$null = New-Item -ItemType Directory -Path $logDir -Force
$pwsh = [System.Environment]::ProcessPath

$selected = if ($CaseId) { @($Cases | Where-Object { $_.Id -in $CaseId }) } else { @($Cases) }
$queue = [System.Collections.Generic.Queue[object]]::new()
foreach ($r in $Round) {
    foreach ($case in $selected) {
        foreach ($a in $Arm) {
            $queue.Enqueue([pscustomobject]@{ CaseId = $case.Id; Skill = $case.Skill; Arm = $a; Run = $r })
        }
    }
}

function Get-SpentUSD {
    $sum = 0.0
    foreach ($f in Get-ChildItem -LiteralPath $OutRoot -Recurse -File -Include 'done.json', 'error.json' -ErrorAction SilentlyContinue) {
        $j = Get-Content -LiteralPath $f.FullName -Raw | ConvertFrom-Json
        if ($f.Name -eq 'done.json') { $sum += [double]$j.costUSD } elseif ($null -ne $j.costUSDSoFar) { $sum += [double]$j.costUSDSoFar }
    }
    $sum
}

$running = [System.Collections.Generic.List[object]]::new()
$started = 0
$hostAlert = $false
# Runs that ended without done.json or error.json spent an unknown amount; each is counted at its full budget.
$unrecordedUSD = 0.0
Write-Host ("{0:u} dispatching {1} runs, throttle {2}, cap {3:N2} USD" -f [datetime]::UtcNow, $queue.Count, $ThrottleLimit, $MaxTotalUSD)
while ($queue.Count -gt 0 -or $running.Count -gt 0) {
    foreach ($job in @($running)) {
        $ended = $job.Process.HasExited
        if (-not $ended -and ([datetime]::Now - $job.Started).TotalMinutes -gt $RunTimeoutMinutes) {
            Write-Host ("{0:u} killing {1} {2} run-{3} after {4} min" -f [datetime]::UtcNow, $job.Item.CaseId, $job.Item.Arm, $job.Item.Run, $RunTimeoutMinutes)
            $job.Process.Kill($true)
            $job.Process.WaitForExit()
            $ended = $true
        }
        if ($ended) {
            $running.Remove($job) | Out-Null
            $runRoot = Join-Path $OutRoot "$($job.Item.Skill)\$($job.Item.CaseId)\$($job.Item.Arm)\run-$($job.Item.Run)"
            if (-not (Test-Path -LiteralPath (Join-Path $runRoot 'done.json')) -and -not (Test-Path -LiteralPath (Join-Path $runRoot 'error.json'))) {
                $unrecordedUSD += $MaxBudgetUSD
            }
            Write-Host ("{0:u} finished {1} {2} run-{3} exit {4}" -f [datetime]::UtcNow, $job.Item.CaseId, $job.Item.Arm, $job.Item.Run, $job.Process.ExitCode)
            if (Test-Path -LiteralPath (Join-Path $runRoot 'host-alert.json')) {
                Write-Host ("{0:u} stopping: run {1} {2} run-{3} changed the host outside its folder or left processes running; {4} runs not started. Read its host-alert.json before going on." -f [datetime]::UtcNow, $job.Item.CaseId, $job.Item.Arm, $job.Item.Run, $queue.Count)
                $queue.Clear()
                $hostAlert = $true
            }
        }
    }

    while ($running.Count -lt $ThrottleLimit -and $queue.Count -gt 0) {
        $spent = $SpentBeforeUSD + (Get-SpentUSD) + $unrecordedUSD
        $committed = $spent + ($running.Count + 1) * $MaxBudgetUSD
        if ($committed -gt $MaxTotalUSD) {
            Write-Host ("{0:u} stopping: {1:N2} USD spent and {2} runs in flight leave no room for another {3:N2} USD run under the {4:N2} USD cap; {5} runs not started" -f [datetime]::UtcNow, $spent, $running.Count, $MaxBudgetUSD, $MaxTotalUSD, $queue.Count)
            $queue.Clear()
            break
        }
        $item = $queue.Dequeue()
        $done = Join-Path $OutRoot "$($item.Skill)\$($item.CaseId)\$($item.Arm)\run-$($item.Run)\done.json"
        if (Test-Path -LiteralPath $done) { continue }
        $log = Join-Path $logDir ("{0}.{1}.run-{2}.log" -f $item.CaseId, $item.Arm, $item.Run)
        $argList = @(
            '-NoProfile', '-File', $runner, '-CaseId', $item.CaseId, '-Arm', $item.Arm, '-Run', $item.Run,
            '-OutRoot', $OutRoot, '-CatalogueRoot', $CatalogueRoot, '-Model', $Model,
            '-MaxBudgetUSD', $MaxBudgetUSD.ToString([cultureinfo]::InvariantCulture), '-AcknowledgeHostAccess'
        )
        $proc = Start-Process -FilePath $pwsh -ArgumentList $argList -RedirectStandardOutput $log -RedirectStandardError "$log.err" -NoNewWindow -PassThru
        $running.Add([pscustomobject]@{ Item = $item; Process = $proc; Started = [datetime]::Now })
        $started++
        Write-Host ("{0:u} started  {1} {2} run-{3} (pid {4}); spent so far {5:N2} USD" -f [datetime]::UtcNow, $item.CaseId, $item.Arm, $item.Run, $proc.Id, $spent)
    }
    Start-Sleep -Seconds 5
}

$total = $SpentBeforeUSD + (Get-SpentUSD) + $unrecordedUSD
Write-Host ("{0:u} dispatcher done: {1} runs started; total spend incl. earlier and unrecorded {2:N2} USD" -f [datetime]::UtcNow, $started, $total)
if ($hostAlert) { exit 3 }
