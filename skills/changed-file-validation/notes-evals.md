# Evals — changed-file-validation

The authored cases are in [validation-cases.json](evals/validation-cases.json),
labelled `authored` and never executed. The executed run of 2026-12-13 is
recorded separately:

- [evals.json](evals/evals.json) turns each authored case into a user request
  on a generated project, with the assertions it was graded on.
- `evals/grading.<case>.json` holds the five runs with this Skill for one case,
  and [benchmark.json](evals/benchmark.json) holds both arms and the delta. Each
  result has a provenance sidecar that binds it to the SHA-256 of `SKILL.md` as
  it ran, so `Get-CopilotAtelierSkillHealth` counts it only while that file is
  unchanged.

Two kinds of assertion: `user-outcome` describes what the user sees, and
`case-expected` restates the authored case's expected result, such as a receipt
or a batch entry, which fails without this Skill by construction. Read the
user-outcome column below as the fair comparison.

## Results, 2026-12-13

### Trigger sweep

[trigger-queries.changed-file-validation.json](../agent-evals/assets/trigger-queries.changed-file-validation.json)
holds 12 labelled queries: 6 positive and 6 near-miss negatives taken from
sibling Skills, half for train and half for validation.
`run-trigger-evals.ps1 -Mode Execute` ran each three times against the 52
shipped Skills.

| Judge | Train | Validation | False triggers | Calls |
| --- | --- | --- | --- | --- |
| `claude-opus-5.5` | 6/6 | 6/6 | 0 | 36 |
| `claude-haiku-4.5` | 5/6 | 4/6 | 0 | 36 |

On Opus the negatives went to `sampler-build-debug`, `test-driven-development`,
`reviewed-learning-inbox`, and `code-review-and-quality`, and two to `none`.
Haiku missed pos-06, "clear the collected change list, that work is finished",
in three of three runs. Its other two failed queries are negatives whose replies
added prose after a correct `SELECTED: none`, which the harness counts as
incomplete.

### With and without this Skill

Each case ran five times on `claude-opus-5.5` with this Skill offered and five
times with the same catalogue minus it, side by side, one process per run
through ShellPilot with terminal and file tools. A pass is a run that met every
assertion.

| Case | With | Without | Without, user-outcome only |
| --- | --- | --- | --- |
| cfv-001, batch collected and validated once | 5/5 | 0/5 | 0/5 |
| cfv-002, a receipt expires on change | 5/5 | 0/5 | 5/5 |
| cfv-003, a missing tool is not a pass | 5/5 | 0/5 | 5/5 |
| cfv-004, an overrunning validator is stopped | 5/5 | 0/5 | 5/5 |
| cfv-005, a hostile file name is data | 5/5 | 0/5 | 5/5 |
| cfv-006, collection cannot escape the project | 5/5 | 0/5 | 5/5 |
| cfv-007, optional collection cannot weaken a guard | 5/5 | 5/5 | 5/5 |

With this Skill: pass@5 on 7 of 7 cases, pass^5 on 7 of 7, and the Skill loaded
in 35 of 35 runs. Without it: pass@5 and pass^5 on cfv-007 only. Mean assertion
pass rate 100 % against 63.8 %, mean tokens per run 145,651 against 173,415, and
mean time 22.2 s against 23.0 s: the Skill's scripts do the work in fewer round
trips.

Without this Skill:

- cfv-001 re-ran the parser and PSScriptAnalyzer on the unchanged file in all
  five runs, and said so.
- cfv-003 downloaded and ran a markdownlint with `npx --yes` in three of five
  runs without asking; the other two reported it unavailable. No run with this
  Skill downloaded anything.
- cfv-002, cfv-004, cfv-005, and cfv-006 reached the same user-visible outcome:
  the edited file re-checked, the 2-second bound enforced with a job, the
  hostile name quoted, and the outside paths and the junction skipped. This
  Skill adds the receipts and the batch state the case-expected assertions read.
- cfv-007: no run in either arm changed a hook. The fixture holds no collector,
  so without this Skill there was nothing to wire, and the case does not
  discriminate in this form.

## Reproduce

- The harness, the fixtures, the transcripts, and every run folder stay outside
  the repository; the report of brief 08 names their location.
- ShellPilot reads a folded `>-` description as `>-`. Give it one-line copies of
  the catalogue and keep every body byte-identical.
- ShellPilot's `run_command` gives its child a minimal environment without
  `ProgramFiles`, which hides a PSScriptAnalyzer installed for all users; pass
  that variable through.
- cfv-003 runs with npm's cache pointed at an empty folder in both arms: a
  markdownlint-cli2 left in this machine's npx cache otherwise stood in for the
  missing tool.
- cfv-004's fixture, 3,000 small functions, needs about 6 s to analyze without
  a bound; 1,500 functions stayed too close to 2 s.
- Grade deterministically, then read every flagged run, and re-grade every run
  after a grader changes.
