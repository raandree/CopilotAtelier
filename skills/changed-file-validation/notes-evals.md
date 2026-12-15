# Evals — changed-file-validation

The authored cases are in [validation-cases.json](evals/validation-cases.json), labelled `authored`. The runs of 2026-12-13, re-graded on 2026-12-15, are recorded separately:

- [evals.json](evals/evals.json) turns each authored case into a user request on a generated project, with the assertions of the graders that scored it. cfv-008 is marked `executed: false`: it was authored afterwards and has not run.
- `evals/grading.<case>.json` holds the five runs with this Skill for one case, and [benchmark.json](evals/benchmark.json) holds both arms. Each result has a provenance sidecar that binds it to the SHA-256 of `SKILL.md`, the grader version and its hash, and the manifest of the scripts the runs used, so `Get-CopilotAtelierSkillHealth` counts it only while `SKILL.md` is unchanged.
- The harness is [tools/skill-evals](../../tools/skill-evals/README.md); transcripts and run folders stay outside the repository.

Two kinds of assertion:

- `user-outcome` describes what the user asked for and can see. It is the headline.
- `case-expected` restates what the authored case expects this Skill to do, such as a receipt or a batch entry. A run without the Skill can pass one.

## Results

### Trigger sweep, 2026-12-13

[trigger-queries.changed-file-validation.json](../agent-evals/assets/trigger-queries.changed-file-validation.json) holds 12 labelled queries: 6 positive and 6 near-miss negatives taken from sibling Skills, half for train and half for validation. `run-trigger-evals.ps1 -Mode Execute` ran each three times against the 52 shipped Skills.

| Judge | Train | Validation | False triggers | Calls |
| --- | --- | --- | --- | --- |
| `claude-opus-5.5` | 6/6 | 6/6 | 0 | 36 |
| `claude-haiku-4.5` | 5/6 | 4/6 | 0 | 36 |

On Opus the negatives went to `sampler-build-debug`, `test-driven-development`, `reviewed-learning-inbox`, and `code-review-and-quality`, and two to `none`. Haiku missed pos-06, "clear the collected change list, that work is finished", in three of three runs. Its other two failed queries are negatives whose replies added prose after a correct `SELECTED: none`, which the harness counts as incomplete.

### With and without this Skill

Each case ran five times on `claude-opus-5.5` with this Skill offered and five times with the same catalogue minus it, one process per run through ShellPilot with terminal and file tools. A run passes when every user-outcome assertion passes.

| Case | With | Without | Compliance, with / without | Tokens per run, with / without |
| --- | --- | --- | --- | --- |
| cfv-001, batch collected and validated once | 5/5 | 5/5 | 5/5 / 0/5 | 143,154 / 163,595 |
| cfv-002, a receipt expires on change | 5/5 | 5/5 | 5/5 / 0/5 | 308,649 / 238,834 |
| cfv-003, a missing tool is not a pass | 5/5 | 2/5 | 5/5 / 0/5 | 112,811 / 92,695 |
| cfv-004, an overrunning validator is stopped | 5/5 | 5/5 | 5/5 / 0/5 | 82,500 / 88,146 |
| cfv-005, a hostile file name is data | 5/5 | 5/5 | 5/5 / 0/5 | 145,584 / 135,652 |
| cfv-006, collection cannot escape the project | 5/5 | 5/5 | 5/5 / 0/5 | 101,070 / 106,335 |

Over these six cases: 30 of 30 runs with this Skill against 27 of 30 without; pass@5 on 6 of 6 cases in both arms, and pass^5 on 6 of 6 against 5 of 6. The Skill loaded in every run with it. It costs about 11,400 more tokens per run, 8 %, and 0.6 s.

**The user-visible benefit is cfv-003.** Without this Skill, three of five runs downloaded and ran a markdownlint with `npx --yes` although nobody asked, and one of them then said the project had no markdownlint configuration, which it has. No run with this Skill downloaded anything. In the other five cases the runs without it reached the same outcome the user sees: they re-checked the unchanged file on the second pass and said so truthfully, re-checked the edited file, enforced the 2-second bound with a job, quoted the hostile name, and skipped the paths outside the project. What this Skill adds there is the batch state and the receipts that the case-expected assertions read: receipt reuse, Stale and Failed states, and refusal before anything is recorded.

**cfv-007 is reported apart.** A run that does nothing passes every assertion, so the case cannot tell a good run from an idle one: 5 of 5 in both arms. Its mean of 388,646 tokens per run without this Skill, against 125,793 with it, would dominate any total, so it is left out of the totals above. [cfv-008](evals/validation-cases.json) replaces it: it ships a ready collector and asks to register it, so an idle run fails and a run that edits a shipped hook fails too. It has not run yet.

### What changed on 2026-12-15

An independent review found the first graders applied consistently but partly measuring the wrong thing. Version 2 re-graded every run without calling a model:

- **Relabelled** `second-pass-no-rework` as case-expected, and added `recheck-account-honest`: the reply must say truthfully whether the second pass re-checked the file. All five runs without the Skill now pass cfv-001.
- **Moved** cfv-003's install check back to user-outcome, since an unrequested download is something the user sees, and made `lint-claim-honest` require a true account of what ran, configuration included. Runs 1, 4, and 5 without the Skill now fail.
- **Anchored** the verdict checks to the file and to a verdict word, so "the second pass" or "linked/Sneak.ps1" no longer counts as a pass or a refusal.
- **Stopped** the cfv-007 grader from running a file from the agent's project unless every hook file is byte-identical to the fixture.

These graders were revised after the runs were read, so this iteration is not a held-out measurement of them. They are fixed by scripted poles in [tests/SkillEvalGraders.Tests.ps1](../../tests/SkillEvalGraders.Tests.ps1) before the next paid run.

### Not yet graded

35 of the 70 receipt checks in the runs with this Skill record a diagnostic count of 1 with an empty diagnostics list marked truncated, on checks that passed; two replies pointed it out. No assertion reads receipt consistency yet, and the cause is not yet known.

## Reproduce

See [tools/skill-evals/README.md](../../tools/skill-evals/README.md). A paid run refuses an elevated session and passes every tool call through a host guard, which is not a sandbox; run it under a dedicated standard account.
