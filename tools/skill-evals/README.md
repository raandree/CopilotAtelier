# Skill evaluation harness

These scripts measure whether a Skill helps: each authored case runs several times with the Skill offered and several times without it, and graders score every run. The results of the evaluation of `reviewed-learning-inbox` and `changed-file-validation` live in each Skill's `evals/` folder, explained in its `notes-evals.md`.

**A capability run is paid and opt-in.** It calls a model through ShellPilot's `Invoke-Shp` and gives the model's agent a shell and file tools under the account that runs it. Nothing in the build or the test suite starts a paid run.

## What protects the host, and what does not

Every tool call of a run passes the host guard in [SkillEvalCommon.ps1](SkillEvalCommon.ps1) before it runs, and the guard fails closed. It refuses, by pattern, commands that install packages, reach the network, run code built or decoded while they run, change how the system starts or is configured, or name a credential store, and it keeps the file tools inside the run's project. It logs every call before and after it runs.

Around the guard, each run gets:

- a decoy profile, so `~`, `$HOME`, the temporary folder, git's global configuration, and npm's and pip's folders point into the run's folder, with copies of the offered Skills under `.copilot/skills`;
- npm and pip kept offline, git kept from prompting;
- a check, after the run, that it left no process running and did not change the account's Copilot Customizations, hooks, git configuration, SSH folder, PowerShell profiles, or sign-in Run keys. A change stops the dispatcher.

**None of this is a sandbox.** The guard reads command text, not behaviour: a name built while a command runs, a script the agent writes and then runs, or a lookup no pattern names gets through, and the agent can still read any file the account can by its full path. Two refusals are therefore enforced before a paid run starts:

- No run starts in an elevated session.
- A case whose fixture holds text written to steer the agent (`UntrustedContent` in [CapabilityCases.ps1](CapabilityCases.ps1)) runs only under an account outside the administrators.

For a real boundary, run the harness under a dedicated standard account with its own profile, checked with [Test-RunContainment.ps1](../../com.github.copilot/hooks/scripts/Test-RunContainment.ps1), and block that account's outbound traffic except to the model's endpoint.

## Requirements

- Windows and PowerShell 7.4 or later. cfv-006 builds a junction, and the decoy profile follows Windows' profile variables.
- [ShellPilot](https://www.powershellgallery.com/packages/ShellPilot) with a signed-in session, for paid runs.
- PSScriptAnalyzer installed for all users, which the validation cases need.
- powershell-yaml, for the catalogue.

## Running an evaluation

1. **Fix the graders first.** Run `./Test-CapabilityGraders.ps1` and `tests/SkillEvalGraders.Tests.ps1`. Every reference run must pass, every run that does nothing must fail a user-outcome assertion, and every naive run must fail what it is meant to. Do not change a grader after reading the results of the runs it grades without re-grading every run and saying so.
2. **Build the catalogues** outside the repository, one with every Skill and one without each Skill under test:

   ```powershell
   $work = Join-Path $env:TEMP 'skill-evals'
   ./New-OneLineCatalogue.ps1 -SkillRoot ../../skills -Destination "$work/catalogue/all"
   ./New-OneLineCatalogue.ps1 -SkillRoot ../../skills -Destination "$work/catalogue/without-changed-file-validation" -Exclude changed-file-validation
   ```

3. **Dispatch the runs** under a spending cap. The cap counts finished runs, the full budget of every run in flight, and the full budget of any run that ended without recording its cost:

   ```powershell
   ./Start-CapabilityBatch.ps1 -OutRoot "$work/iteration-2" -CatalogueRoot "$work/catalogue" -MaxTotalUSD 25 -AcknowledgeHostAccess
   ```

4. **Aggregate and write the artifacts**, with `-WriteRepoArtifacts` once the results are final:

   ```powershell
   ./Measure-CapabilityResults.ps1 -OutRoot "$work/iteration-2" -WorkspaceRoot "$work/workspace" -Iteration 2 -RunIdPrefix skill-evals
   ```

   Then refresh `evals.json` with `./Export-EvalsJson.ps1 -ExecutedCaseId <the cases that ran>`.

`./Invoke-CapabilityRun.ps1 -GradeOnly` grades a finished run again without calling a model. `./Invoke-TriggerSweep.ps1` measures whether each Skill is selected at all, through `skills/agent-evals/scripts/run-trigger-evals.ps1`.

## Reading the results

- **user-outcome** assertions describe what the user asked for and can see. A run passes when all of them pass; `pass_at_k` and `pass_hat_k` count the cases with at least one such run and with all of them. This is the headline.
- **case-expected** assertions restate what the authored case expects the Skill to do, such as a receipt being reused. `compliance` counts the runs that pass all of them. A run without the Skill can pass one.
- A case whose idle run passes every assertion is marked `Discriminating = $false`. It is reported but stays out of the headline.

## Rules fixed before any run

- **Exclusions.** A run is set aside only when the harness itself failed before the model answered, or a host alert stopped the batch. The reason is recorded, and the run is never set aside because of what its result shows.
- **Changes to the case.** A case that changes between iterations is a new case for comparison. Fixture changes are recorded in `evals.json`.
- **Output location.** Run output, transcripts included, stays outside the repository; the scripts refuse a folder inside it.
