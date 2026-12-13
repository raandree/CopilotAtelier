---
status: current
last-verified: 2026-12-13
owner: software-engineer
source: CHANGELOG.md and git history
---

# Progress

## Project status

Copilot Atelier's latest full GitHub release is `v6.1.0`, published 2026-11-11
at 19:56 UTC to GitHub and the PowerShell Gallery from `a3167d8` (#54), the
commit CI had published as `6.1.0-preview0026`. The changelog rollover #55
(`f358226`) followed at 23:43 UTC; its CI run (43122012334, GitVersion
`6.1.1-preview.1`) published nothing (Deploy skipped, confirmed 2026-11-12). The newest
pre-release is `6.2.0-preview0010`, which CI published from #66 (`db1e779`, run 43962311087) on 2026-11-16
at 22:23 UTC; the merge runs of #67 (49081302165) and #68 (49083072842) had not finished at this record. Incremental work is tracked under `[Unreleased]` in `CHANGELOG.md`.

## Recent milestones

- **2026-12-13**: Brief 08, the paid evals of `reviewed-learning-inbox` and `changed-file-validation` (`software-engineer`, owner's yes, no cap):
  both trigger sets on `claude-opus-5.5` (6/6 train, 6/6 validation, no false trigger) and `claude-haiku-4.5`; every authored case five times
  with and without its Skill on Opus, 15/15 against 0/15 and 35/35 against 5/35 runs. Results with provenance in each Skill's `evals/`, so the
  health report counts 3 and 7 executed runs; 16.99 USD; on `ai/skill-evals`, not pushed.
- **2026-12-13**: Branch cleanup on the owner's rulings: the agent opened #67 and #68 under a Remote grant and squash-merged each only after its CI
  passed on three systems, each squash tree checked; `ai/brief-19-records` deleted here and on GitHub; the never-pushed research of 2026-11-11 moved
  unchanged onto `ai/obsolescence-research`, without its stale `activeContext.md` and `progress.md` edits; the SDK worktree and merged branches removed.
- **2026-12-12**: Brief 06, the plan-review re-check (`software-engineer`), merged as #67 (`5f9f62d`): `npm audit` found 3 high, 2 low; the
  lockfile fixed the high ones and Mermaid 12.4.1 (owner's yes; Node floor 22.12) the low KaTeX one, so none remains. A diagram's `%%{init}%%` or frontmatter
  could turn on HTML labels, which the page then stripped: Mermaid's `secure` list now holds `htmlLabels`. New CI job `Plan Review Package` (owner's yes).
  `npm test` 256 of 256 (Node 22.12, 25.6, 26.15), Edge 46 of 46; gate 6,154 passed, 0 failed, 91.61 %. The SDK 2.0 port merged as #68 (`45f3f85`).
- **2026-11-16**: Brief 19, the publish step (`software-engineer`, three chats, every remote step the owner's): #59 to #65 merged as `10fd024`,
  `a71f63f`, `f3f41ec`, `deca98d`, `ce189c5`, `5edc716` and `bd28133`, each squash tree equal to its rebased tip and each CI green on three
  systems. #62's first CI failed one relay row off Windows (a fixture gap); a test-only fix, on the owner's ruling, rode in its squash; an
  early read of the stack's top (`ai/stack-preview`) showed 14, 15 and 18 green first. `~/.copilot` redeployed from `bd28133`, 277 files equal.
- **2026-11-14**: Brief 18, the module path of every hook line (`software-engineer`, a controller run), on `ai/guard-module-shadowing`, stacked
  on brief 15, not pushed. Option 3 under the owner's delegation: all 18 PowerShell hook lines set `PSModulePath` to their own `Modules` folder
  through .NET types before any command, and `HookContract` holds a line to that pin and plants a tripwire module (R12-02, R12-08). Red first;
  12 and then 25 mutants caught. Request changes, then Approve with changes (R18-09, records); gate 6,231 passed, 0 failed, 91.61 %. Verifier `32558cf0…2842`.
- **2026-11-14**: Brief 15, a CI retry for the Gallery bootstrap (`software-engineer`, a controller run), on `ai/ci-gallery-bootstrap-retry`,
  stacked on brief 14, not pushed. The `Package Module` job resolves its dependencies in a step of its own: up to three attempts, 15 and 45 s
  apart, each in a new pwsh, each retry without what a failed attempt saved, 15 minutes at most; `pack`, the tests and the release run once.
  Red first; every mutant caught. Approve with eight Nits, then Approve with two, all fixed; gate 6,073 passed, 0 failed, 91.61 %.
- **2026-11-14**: Brief 14, a run id for `-Revalidate` (`software-engineer`, a controller run), on `ai/revalidate-run-id`, stacked on brief 12,
  not pushed. Design (a) under the owner's delegation: the profile names its run in `runId` (`schemaVersion` 2, new for every run), and
  `LedgerRun` requires every validated ledger record to carry it, so another run's sealed ledger no longer revalidates. Red first; N02 caught in
  six forms. Approve with changes, then Approve with two Nits; gate 6,064 passed, 0 failed, 91.61 %. Verifier `9e150ba8…5c65`; appender unchanged.
- **2026-11-14**: Brief 12, the module folders in `WritableRoots` (`software-engineer`, a controller run), on `ai/writable-roots-module-folders`,
  stacked on brief 17, not pushed. Q1 to Q4 under the owner's delegation: the check also measures every place PowerShell loads modules from,
  Windows PowerShell 5.1's included, inside a declared root or not; a place this identity can replace counts as writable; every path and reason
  is relayed. Red first; 64 mutants, X09 equivalent. Request changes twice (R12-01 to R12-09), then Approve; gate 5,989 passed, 0 failed, 91.61 %.

## Stable capabilities

- Deterministic lifecycle hooks that block remote mutation (a Grant marker in the
  user's own prompt authorizes one) and prove Memory Bank presence without relying
  on model compliance.
- Screenshot documentation for modifiable Windows applications, existing or
  third-party executables without source access, and windows the user already
  has open.
- One-command, idempotent Setup script with Windows, macOS, and Linux path
  handling.
- One Canonical target exposed through `~/.copilot` Discovery links, with
  opt-in Claude Code and Agent Skills links.
- Agent plugin packaging for installation from a Git URL.
- Role-specific Custom agents with Agent-to-agent handoffs, model priority
  arrays, and explicit subagent eligibility.
- File-scoped Instructions and on-demand Skills with declared environment
  requirements.
- Prompt templates for repeatable development, research, legal, and operations
  workflows.
- Detached Pester and build execution with persistent completion evidence.
  Short runs have a bounded async result waiter; longer runs keep heartbeat ticks.
  Test-first behavior changes, regression guards, risk-scaled review, and
  agentic-security checks. Routed Memory Bank loading with deterministic
  non-inferiority, health, provenance, route-coverage, compactness, and rollback checks.

## Open work

- Desktop `CopilotAtelier New\LEDGER.md` keeps the queue's history (01-08 and P2-P20) with
  Decision 0028 gates, dependencies, and duplicate/superseded references; the open prompts
  are in Desktop `CopilotAtelier-handoffs` (start with `00-README.md`).
- Close #49 when you like; its reply is posted, and CI run 43122012334 (the #55 merge) published nothing.
- Optionally record both runtime receipts again on runtime 1.0.122 and CLI 1.0.125; their outcomes match the committed ones (`docs/client-adapter-evals.md`).
- Rule on the nine-step plan of the research dossier of 2026-11-11 (`investigation-customization-obsolescence-risk.md`); its step 1, the hook backstop, holds
  since #68 and the guard's denial of a live push on 2026-12-12.
- Probe VS Code Local's hook input for the Skill and file tools (tool names, payload, `matcher`) before
  any collector is reconsidered; brief 05 verified only the SDK host and Copilot CLI, offline.
- Push `ai/travel-photo-diary-skill` from the other machine (`C:\Git\CopilotAtelier`, worktree
  `C:\Git\CopilotAtelier-travel-photo-diary`); it is not on GitHub (checked 2026-11-10). Until it
  is, the boundary between it and the `travel-handbook` Skill stays provisional.
- Sign in to Reddit once in the CareerAuthBrowser profile and run `reddit-read` live: the task is
  tested against a fake browser only, so its refusal of redirects is unverified against live Reddit.
- Delete any `extracted\all-cookies.json` that a `dump-cookies` run before brief 03 left in
  `%LOCALAPPDATA%\CareerAuthBrowser`: it holds cookie values in plaintext.
- `auth-state/` of `authenticated-web-extraction` keeps other sites' session cookies in plaintext for any agent with a shell, and
  `quarantined-reader` can read it; encrypting it (option 2 of brief 16) and brief 16's two other follow-ups are in the handoff `backlog.md`.
- Confirm the clock pin live in a new VS Code agent-host chat and in VS Code Local
  (the Copilot CLI runtime stood in for them when it was redeployed on
  2026-10-11; `main` is pushed and `origin/ai/session-clock-path` is gone).
  Decision 0024 lists the cases that stay open.
- One-process `windows` launcher (ruling A11): separate work against Decision
  0016, kept here because Decision records here are accepted or superseded.
  Adopt only if `tests/HookLauncher.Tests.ps1` passes unchanged (`cmd.exe`,
  `sh`, an outer PowerShell, `HOME` unset), a deny still exits `2` and blocks
  in both hosts, a Meter run on Prox1 and RAANDREE3 shows the saving, and
  Decision 0028's levels are re-baselined in the same change.
- Confirm live in a fresh agent-host chat that `software-engineer` calls
  `web_fetch` for `#web/fetch`; drop the paired runtime names once
  github/copilot-cli#4594 ships fixed, per decision 0026's removal condition.
- Run prompt 04 on the hand-patched machine.
- Copilot SDK chats load every Instruction twice, once as `C:\Users\…` and once
  as `c:\Users\…`. VS Code discovers `~/.copilot/instructions` as a default
  `copilot-personal` source, and the SDK runtime has its own user-instruction
  discovery (`COPILOT_CUSTOM_INSTRUCTIONS_DIRS`). Report it upstream: turning
  off either source affects every chat.
- Unfixed Minor findings from the 2026-10-02 reviews (assessment log):
  - Hooks: SEC-07 (camelCase `toolArgs`), SEC-08 (Bypass without an integrity
    check), SEC-09 and SEC-10 (test gaps), SEC-12 (the override applies to
    the whole environment), SEC-15 (a dead UNC `PLUGIN_ROOT` still outlasts
    the timeout), SEC-34 (a batch beside 25,000 small objects falls onto the
    raw path and is blocked as a push; options in the assessment log).
  - Versioning and heartbeat: F-02 (fail fast on permanent `IOException`s),
    F-06 (sweep stale `.tmp` files), F-09 (Constrained Language Mode).
  - Accepted and documented: SEC-14, SEC-16, SEC-19 (`command` has no exit
    pass-through), SEC-27 (the limit can overrun by about 1.5 s), SEC-28 and
    escaped-key splits (known evasions), SEC-30 and oversized payloads blocked
    as not inspected in time (git-dense over 1 MB; under pwsh, batches over
    about 16,000 command entries, which Windows PowerShell allows), the raw
    path pairing fields across entries (errs toward blocking), and a linear
    standard-input read (about 120 MB to outlast the timeout).
- Split research delegation into a read-only code explorer and a public-source
  researcher instead of granting the full `research-analyst` tool surface, and
  review the twelve-agent browser allow-list role by role, adding explicit
  public, authenticated, credential, upload, and irreversible-action bounds to
  every retained browser workflow.
- Replace the three handwritten agent-frontmatter parsers with one shared YAML
  parser and fixtures that prove malformed nested handoffs and lists fail, and
  capture the trigger-eval harness's expected simulated backend failure and the
  Meter tests' 15 simulated crashed launches (Invoke-Build records
  `Write-Warning` despite `-WarningAction SilentlyContinue`) so the successful
  full build emits no warning.
- Restore a Windows PowerShell 5.1 CI leg now that `Repair_ManifestEncoding`
  fixes the manifest. Re-adding it guards the fix and the heartbeat's
  `MoveFile` path (review F-03), and needs the `ci.yml` `shell: pwsh` steps
  distinguished from `powershell.exe`. The hook tests' process helpers use
  .NET-only `ProcessStartInfo.ArgumentList` and `Kill($true)`; port or skip them.
- Run the twelve trigger-query sets that never ran, then cover the Skills still on the `SkillTriggerCoverage` uncovered
  baseline. Run so far: `subagent-dispatch` (2026-10-21), `reviewed-learning-inbox` and `changed-file-validation` (2026-12-13,
  brief 08), and `skill-creator` (2026-08; validation fell after its edit). ShellPilot reads a folded `>-` description as `>-`,
  which likely explains why no Skill loaded in the wiki case; give it one-line copies. Native discovery is still unmeasured.
- Brief 08's proposals for the two Skills (report): stale `Evaluation` text and case data, Haiku's two missed queries, a
  sharper cfv-007 prompt; and whether to version its harness, which stays outside the repository.
- Split the nine Skills on the `SkillFrontmatter` over-budget baseline into
  bodies under 500 lines plus one-level references, one per change, removing
  each from the baseline as it lands; `german-legal-research` at 780 is worst.
- Continue splitting oversized auto-applied Instructions into concise enforced
  rules plus on-demand Skill references. Keep Custom agent bodies within
  explicit prompt budgets and add deterministic regression checks for other
  frequently used agents.
- Extend the routing eval set when real retrieval failures are observed, and add
  Markdown linting to continuous integration when the runtime is available.
- Review model identifiers when Copilot model availability changes; the last
  entry of every agent `model` array must stay GA.
- Curate `techContext.md` and `systemPatterns.md` when either approaches its
  line budget; `systemPatterns.md` runs close to its 110-line cap, so any new
  Decision record or relationship needs a trim in the same edit.

## Retention policy

This file keeps current state and recent milestones only. `CHANGELOG.md` and git
history are the authoritative sources for older implementation detail, release
history, and superseded decisions.

Curate the oldest milestones as soon as `Test-MemoryBankHealth.ps1` reports
`LineBudgetNearLimit` for this file. Waiting for `LineBudgetExceeded` means the
breach is discovered by a red CI build rather than by a local run.
