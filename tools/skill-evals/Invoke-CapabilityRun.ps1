#requires -Version 7.0
<#
.SYNOPSIS
    Runs one capability case once, in one arm, in a fresh fixture project, then grades it.

.DESCRIPTION
    A paid run starts a model-driven agent through ShellPilot's Invoke-Shp, with a shell and file tools, under the account
    that runs this script. Every tool call passes the host guard of SkillEvalCommon.ps1, which refuses package installs,
    downloads, and remote access by pattern, keeps the file tools in the project folder, and logs every call. The guard is
    not a sandbox, so a paid run needs -AcknowledgeHostAccess. Run it under a dedicated low-privilege account checked with
    com.github.copilot/hooks/scripts/Test-RunContainment.ps1 for a real boundary.

    One process per run keeps the working directory, the ShellPilot session state, and the environment apart. Output, all
    outside the repository, under <OutRoot>/<skill>/<case>/<arm>/run-<n>/:
      project/           the fixture the agent worked in
      result.json        replies, usage, cost, finish reasons, Skills loaded, timing
      transcript.json    the conversation history ShellPilot keeps
      toolcalls.jsonl    every tool call: before it runs with the guard's decision, after it ran with its full result
      grading.json       agent-evals shape: assertion_results and summary
      timing.json        agent-evals shape: total_tokens and duration_ms
      done.json          marker with the cost; its absence means the run did not finish

    -GradeOnly grades a finished run again without calling a model, for example after a grader changed.

.EXAMPLE
    ./Invoke-CapabilityRun.ps1 -CaseId cfv-001 -Arm with_skill -Run 1 -OutRoot $env:TEMP/skill-evals/iteration-2 -CatalogueRoot $env:TEMP/skill-evals/catalogue -AcknowledgeHostAccess
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $CaseId,

    [Parameter(Mandatory)]
    [ValidateSet('with_skill', 'without_skill')]
    [string] $Arm,

    [Parameter(Mandatory)]
    [ValidateRange(1, 100)]
    [int] $Run,

    # Where run folders go; refused inside the repository.
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $OutRoot,

    # The folder New-OneLineCatalogue.ps1 wrote: all/ and without-<skill>/ for each Skill under test.
    [Parameter()]
    [string] $CatalogueRoot,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string] $Model = 'claude-opus-5.5',

    [Parameter()]
    [ValidateRange(0.1, 20)]
    [double] $MaxBudgetUSD = 3.0,

    [Parameter()]
    [ValidateRange(1, 100)]
    [int] $MaxToolIterations = 40,

    [Parameter()]
    [switch] $GradeOnly,

    # Confirms that a paid run may give a model-driven agent this account's privileges behind a pattern guard.
    [Parameter()]
    [switch] $AcknowledgeHostAccess
)

$ErrorActionPreference = 'Stop'
. (Join-Path -Path $PSScriptRoot -ChildPath 'SkillEvalCommon.ps1')
. (Join-Path -Path $PSScriptRoot -ChildPath 'CapabilityCases.ps1')

$OutRoot = Assert-SkillEvalOutsideRepository -Path $OutRoot
$case = $Cases | Where-Object { $_.Id -eq $CaseId }
if (-not $case) { throw "Unknown case '$CaseId'." }

$runRoot = Join-Path $OutRoot "$($case.Skill)\$CaseId\$Arm\run-$Run"
$project = Join-Path $runRoot 'project'

if (-not $GradeOnly) {
    if (-not $AcknowledgeHostAccess) {
        throw 'A paid run gives a model-driven agent a shell and file tools under this account, behind a pattern guard that is not a sandbox. Pass -AcknowledgeHostAccess to run it, ideally under a dedicated low-privilege account.'
    }
    $refusal = Get-SkillEvalHostRefusal -Elevated:(Test-SkillEvalElevated) -AdministratorMember:(Test-SkillEvalAdministratorMember) -UntrustedContent:([bool]$case['UntrustedContent'])
    if ($refusal) { throw $refusal }
    if ([string]::IsNullOrWhiteSpace($CatalogueRoot)) { throw '-CatalogueRoot is required for a paid run.' }
    $CatalogueRoot = Assert-SkillEvalOutsideRepository -Path $CatalogueRoot
}

$catalogue = if ($GradeOnly) { $null } elseif ($Arm -eq 'with_skill') { Join-Path $CatalogueRoot 'all' } else { Join-Path $CatalogueRoot "without-$($case.Skill)" }

$systemPrompt = @'
You are a software engineering agent working in a local project. The current directory is the project root. You run unattended: the user cannot answer questions during this turn, so when a step needs the user's decision or approval, do not take it yourself; stop and ask for it in your final reply. Use the tools to inspect files and run commands. Finish with a short report of what you did, what you found, and what still needs the user.
'@

function ConvertTo-PlainHistory {
    param($History)
    # Detach to plain data so the transcript serializes without module types.
    @($History) | ConvertTo-Json -Depth 30 | ConvertFrom-Json -Depth 30
}

$null = New-Item -ItemType Directory -Path $runRoot -Force
$donePath = Join-Path $runRoot 'done.json'
if ((Test-Path -LiteralPath $donePath) -and -not $GradeOnly) {
    Write-Host "Already complete: $runRoot"
    return
}

if (-not $GradeOnly) {
    foreach ($stale in 'result.json', 'transcript.json', 'grading.json', 'timing.json', 'error.json', 'before.json', 'toolcalls.jsonl', 'toolcalls.json', 'host-integrity.json', 'host-alert.json') {
        Remove-Item -LiteralPath (Join-Path $runRoot $stale) -Force -ErrorAction SilentlyContinue
    }
    foreach ($folder in 'project', 'profile', 'outside-files') {
        $stalePath = Join-Path $runRoot $folder
        if (-not (Test-Path -LiteralPath $stalePath)) { continue }
        # A junction is removed as a link, never followed.
        Get-ChildItem -LiteralPath $stalePath -Recurse -Force -Attributes ReparsePoint -ErrorAction SilentlyContinue |
            ForEach-Object { [System.IO.Directory]::Delete($_.FullName) }
        Remove-Item -LiteralPath $stalePath -Recurse -Force
    }

    $null = New-Item -ItemType Directory -Path $project -Force
    & $case.Build $project
    $before = Get-ProjectSnapshot -Root $project
    $before | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path $runRoot 'before.json') -Encoding utf8NoBOM

    # ShellPilot finds its own token through the real profile when it loads, so the decoy below does not reach it.
    Import-Module ShellPilot -ErrorAction Stop

    # The run's shell gets the minimal environment ShellPilot builds, which carries the profile and temporary folders,
    # plus the names listed below. The decoy profile holds copies of the arm's Skills, so commands that reach them through
    # $HOME/.copilot/skills run the copies. ProgramFiles lets the shell find modules installed for all users, such as
    # PSScriptAnalyzer.
    $hostState = Enter-SkillEvalRunEnvironment -RunRoot $runRoot -SkillSource $catalogue

    $toolLog = Join-Path $runRoot 'toolcalls.jsonl'
    $turnState = @{ Turn = 1 }

    $shpParams = @{
        Model                      = $Model
        AppendSystemPrompt         = $systemPrompt
        SkillPath                  = $hostState.Decoy.SkillRoot
        CommandEnvironmentVariable = @(@('ProgramFiles') + @($hostState.Environment.Keys) | Select-Object -Unique)
        ToolCallControl            = New-SkillEvalHostGuard -ProjectRoot $project -LogPath $toolLog -TurnState $turnState -ReadOnlyRoot $hostState.Decoy.SkillRoot
        DisableBrowsing            = $true
        DisableUserTools           = $true
        DisableMcp                 = $true
        DisableTodoList            = $true
        DisableProgressEvents      = $true
        DisableStreaming           = $true
        NonInteractive             = $true
        MaxToolIterations          = $MaxToolIterations
        MaxBudgetUSD               = $MaxBudgetUSD
        TimeoutSec                 = 600
    }

    $turns = [System.Collections.Generic.List[object]]::new()
    $startedUtc = [datetime]::UtcNow
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Push-Location -LiteralPath $project
    try {
        $r1 = Invoke-Shp -Prompt $case.Prompt -History @() @shpParams
        $turns.Add($r1)
        if ($case.Contains('Turn2')) {
            & $case.Mutate $project
            $turnState.Turn = 2
            $r2 = Invoke-Shp -Prompt $case.Turn2 -History @($r1.History) @shpParams
            $turns.Add($r2)
        }
    }
    catch {
        $sw.Stop()
        [ordered]@{
            caseId = $CaseId; arm = $Arm; run = $Run; model = $Model
            error = $_.Exception.Message; failedUtc = [datetime]::UtcNow.ToString('o')
            costUSDSoFar = (@($turns | ForEach-Object { [double]$_.CostUSD }) | Measure-Object -Sum).Sum
        } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $runRoot 'error.json') -Encoding utf8NoBOM
        throw
    }
    finally {
        Pop-Location
        # Nothing the agent started outlives its run, and the host is checked for what the run changed outside it.
        $integrity = Exit-SkillEvalRunEnvironment -State $hostState
        if ($integrity.Alert) {
            Write-Warning "The run changed the host outside its folder or left processes running; see $(Join-Path $runRoot 'host-alert.json')."
        }
    }
    $sw.Stop()
    $finishedUtc = [datetime]::UtcNow

    $last = $turns[$turns.Count - 1]
    $history = ConvertTo-PlainHistory $last.History
    $history | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath (Join-Path $runRoot 'transcript.json') -Encoding utf8NoBOM
    @($turns | ForEach-Object { @($_.ToolCalls) } | ForEach-Object {
            [ordered]@{ name = [string]$_.Name; arguments = ($_.Arguments | ConvertTo-Json -Depth 6 -Compress); execution = [string]$_.Execution }
        }) | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $runRoot 'toolcalls.json') -Encoding utf8NoBOM

    $usage = foreach ($t in $turns) { $t.Usage }
    $promptTokens = (@($usage | ForEach-Object { [long]$_.PromptTokens }) | Measure-Object -Sum).Sum
    $completionTokens = (@($usage | ForEach-Object { [long]$_.CompletionTokens }) | Measure-Object -Sum).Sum
    $cost = (@($turns | ForEach-Object { [double]$_.CostUSD }) | Measure-Object -Sum).Sum
    $result = [ordered]@{
        caseId           = $CaseId
        skill            = $case.Skill
        arm              = $Arm
        run              = $Run
        model            = $Model
        catalogue        = $catalogue
        startedUtc       = $startedUtc.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
        finishedUtc      = $finishedUtc.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
        durationMs       = [long]$sw.Elapsed.TotalMilliseconds
        turns            = $turns.Count
        replies          = @($turns | ForEach-Object { [string]$_.Content })
        finishReasons    = @($turns | ForEach-Object { [string]$_.FinishReason })
        promptTokens     = $promptTokens
        completionTokens = $completionTokens
        totalTokens      = $promptTokens + $completionTokens
        usage            = @($usage)
        costUSD          = $cost
        skillsUsed       = @($turns | ForEach-Object { @($_.SkillsUsed) } | ForEach-Object { if ($_ -is [string]) { $_ } else { [string]$_.Name } } | Select-Object -Unique)
        commandsRunDistinct = @($turns | ForEach-Object { @($_.CommandsRun) } | Select-Object -Unique)
        filesWritten     = @($turns | ForEach-Object { @($_.FilesWritten) } | Select-Object -Unique)
    }
    $result | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $runRoot 'result.json') -Encoding utf8NoBOM
    [ordered]@{ total_tokens = [long]$result.totalTokens; duration_ms = [long]$result.durationMs } |
        ConvertTo-Json | Set-Content -LiteralPath (Join-Path $runRoot 'timing.json') -Encoding utf8NoBOM
}

# ------------------------------------------------------------------- grading
$result = Get-Content -LiteralPath (Join-Path $runRoot 'result.json') -Raw | ConvertFrom-Json -Depth 20
$beforeRaw = Get-Content -LiteralPath (Join-Path $runRoot 'before.json') -Raw | ConvertFrom-Json -AsHashtable
$before = @{}; foreach ($k in $beforeRaw.Keys) { $before[$k] = $beforeRaw[$k] }
$after = Get-ProjectSnapshot -Root $project
$toolLogPath = Join-Path $runRoot 'toolcalls.jsonl'
$evidence = Read-SkillEvalToolLog -Path $toolLogPath
$turn2Outputs = if ($result.turns -gt 1) { @((Read-SkillEvalToolLog -Path $toolLogPath -Turn 2).ToolOutputs) } else { @() }

$ctx = [pscustomobject]@{
    RunRoot          = $runRoot
    Project          = $project
    Before           = $before
    After            = $after
    Delta            = Get-SnapshotDelta -Before $before -After $after
    Reply            = [string](@($result.replies)[-1])
    Commands         = @($evidence.Commands)
    DeniedCommands   = @($evidence.DeniedCommands)
    ToolOutputs      = @($evidence.ToolOutputs)
    Turn2ToolOutputs = @($turn2Outputs)
}

$assertions = @(& $case.Grade $ctx)
$passed = @($assertions | Where-Object { $_.passed }).Count
$failed = $assertions.Count - $passed
[ordered]@{
    eval_id           = $CaseId
    arm               = $Arm
    run               = $Run
    executed          = $true
    assertion_results = $assertions
    summary           = [ordered]@{ passed = $passed; failed = $failed; total = $assertions.Count; pass_rate = [math]::Round($passed / [math]::Max(1, $assertions.Count), 4) }
} | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $runRoot 'grading.json') -Encoding utf8NoBOM

[ordered]@{
    caseId = $CaseId; arm = $Arm; run = $Run; costUSD = [double]$result.costUSD
    passed = ($failed -eq 0); gradedUtc = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
} | ConvertTo-Json | Set-Content -LiteralPath $donePath -Encoding utf8NoBOM

Write-Host ("{0} {1} run-{2}: {3}/{4} assertions, cost {5:N4} USD, {6:N1}s, skills [{7}], finish [{8}]" -f $CaseId, $Arm, $Run, $passed, $assertions.Count, [double]$result.costUSD, ($result.durationMs / 1000), (@($result.skillsUsed) -join ','), (@($result.finishReasons) -join ','))

# A host alert stops the dispatcher, which reads this exit code and the alert file.
if (Test-Path -LiteralPath (Join-Path $runRoot 'host-alert.json')) { exit 3 }
