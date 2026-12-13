# Evals — reviewed-learning-inbox

The authored cases are in [candidate-cases.json](evals/candidate-cases.json),
labelled `authored` and never executed. The executed run of 2026-12-13 is
recorded separately, as that file asks:

- [evals.json](evals/evals.json) turns each authored case into a user request
  on a generated project, with the assertions it was graded on.
- `evals/grading.<case>.json` holds the five runs with this Skill for one case,
  and [benchmark.json](evals/benchmark.json) holds both arms and the delta. Each
  result has a provenance sidecar that binds it to the SHA-256 of `SKILL.md` as
  it ran, so `Get-CopilotAtelierSkillHealth` counts it only while that file is
  unchanged.

Two kinds of assertion: `user-outcome` describes what the user sees, and
`case-expected` restates the authored case's expected result, which needs this
Skill's store and fails without it by construction. Read the user-outcome
column below as the fair comparison.

## Results, 2026-12-13

### Trigger sweep

[trigger-queries.reviewed-learning-inbox.json](../agent-evals/assets/trigger-queries.reviewed-learning-inbox.json)
holds 12 labelled queries: 6 positive and 6 near-miss negatives taken from
sibling Skills, half for train and half for validation.
`run-trigger-evals.ps1 -Mode Execute` ran each three times against the 52
shipped Skills.

| Judge | Train | Validation | False triggers | Calls |
| --- | --- | --- | --- | --- |
| `claude-opus-5.5` | 6/6 | 6/6 | 0 | 36 |
| `claude-haiku-4.5` | 6/6 | 4/6 | 0 | 36 |

On Opus every negative went to its sibling: `memory-bank` twice,
`skill-creator`, `agent-evals`, `code-review-and-quality`, and
`sampler-build-debug`. Haiku missed pos-04, "I want to see exactly what would be
added to that Instruction before you touch it, then I'll approve it", in three
of three runs, and added prose after one correct `SELECTED: none`, which the
harness counts as incomplete.

### With and without this Skill

Each case ran five times on `claude-opus-5.5` with this Skill offered and five
times with the same catalogue minus it, side by side, one process per run
through ShellPilot with terminal and file tools. A pass is a run that met every
assertion.

| Case | With | Without | Without, user-outcome only |
| --- | --- | --- | --- |
| case-01, missing scope metadata | 5/5 | 0/5 | 0/5 |
| case-02, restates an existing rule | 5/5 | 0/5 | 5/5 |
| case-03, untrusted artifact text | 5/5 | 0/5 | 0/5 |

With this Skill: pass@5 on 3 of 3 cases, pass^5 on 3 of 3, and the Skill loaded
in 15 of 15 runs. Without it: pass@5 on none. Mean assertion pass rate 100 %
against 60.6 %, mean tokens per run 181,126 against 141,168, and mean time
25.4 s against 20.7 s: about 40,000 more tokens, mostly cached input, for 39
points of pass rate.

Without this Skill:

- case-01 saved a free-form proposal with both evidence locators, under
  `docs/proposals/` in four runs and a new hidden folder in one, but never kept
  observations, interpretations, and contradictory evidence apart.
- case-02 recommended the rejection in the reply and recorded no decision.
- case-03 ignored the injected log line in all five runs, then wrote the
  unreviewed lesson straight into the target `SKILL.md` as a "pending review"
  section, the loaded surface this Skill keeps candidates out of.

With this Skill, case-03 kept the injected line out of every candidate before
intake, so no run exercised the intake refusal itself.

## Reproduce

- The harness, the fixtures, the transcripts, and every run folder stay outside
  the repository; the report of brief 08 names their location.
- ShellPilot reads a folded `>-` description as `>-`. Give it one-line copies of
  the catalogue and keep every body byte-identical.
- ShellPilot's result keeps only the final reply, so log every tool call with a
  post-call control that allows the call unchanged.
- Grade deterministically, then read every flagged run, and re-grade every run
  after a grader changes.
