---
status: current
last-verified: 2026-12-29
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
pre-release is `7.0.0-preview0001`, which CI published from #75 (`ed74ff2`, run 52622238962, green on three systems) on 2026-12-29 at 22:59 UTC, after #74
(`feb8e04`, run 52532251385) published `6.2.0-preview0018`. Incremental work is tracked under `[Unreleased]` in `CHANGELOG.md`.

## Recent milestones

- **2026-12-29**: Brief 21, the Copilot CLI's tool approval, merged by the owner as #75 (`ed74ff2`; Decision 0030; breaking, so 7.0.0): installation, update, and Setup no longer set
  `COPILOT_ALLOW_ALL=1`; `-AllowAllCopilotCliTools` opts in; install, update, and uninstall warn while it is on and name the removal command (owner: leave and warn). The README launcher's
  `-AllowAllTools` passes `--allow-all-tools` (owner accepted). Measured free on CLI 1.0.125 against a fake model; case C7 repeats it. Test-first through a mockable environment function; no test writes the User scope.
  Review: Approve with changes, no Blocker or Major; 12 findings fixed, R21-13 (a deliberate opt-in is warned about on every update) declined under the owner's ruling. Full gate on `be25ec6` 6,662 passed, 0 failed. Owner: 7.0.0 directly, no stable 6.2.0 from `feb8e04`.
- **2026-12-28**: Brief 09, the adapter rollout, merged by the owner as #74 (`feb8e04`) on 2026-12-29: `troubleshooter` and `software-architect` adapted for the Copilot CLI, chosen
  under delegation (the owner runs none in the CLI), after a groundwork commit: per-agent workflow tables (`software-engineer` byte-identical), a fail-closed
  `-RequiredWorkflow`, and an installer that skips the home when an adapted profile does not compose. C1 to C3 passed for both on CLI 1.0.125
  (`RuntimeVerified` for loading and the tool surface); no behavioral case ran, no paid run. Review: Request changes (R09-01, the troubleshooter with
  pre-approved tools; R09-02, overclaims), fixed in `c94ffe7` and `31351e0`, follow-up Approve; the README launcher now clears `COPILOT_ALLOW_ALL`.
- **2026-12-27**: PR #73 (brief 20) merged by the owner as `25fc42e`. CI's audit of `tools/plan-review` had failed on two high advisories that began to match after
  2026-12-17, on `main` too: `parse5` (jsdom 26.1.0 to 28.1.0) and `es-toolkit` (1.54.0). Neither reachable; `npm test` 256 of 256 on Node 22.12, 25.6, and 26.15,
  Edge 46 of 46. The next run lost its macOS job to a shortage of GitHub runners; the rerun passed on all three systems.
- **2026-12-16 to 2026-12-18**: Brief 20, a Copilot CLI home with the lifecycle and the push guard (`software-engineer`, layout A on the owner's
  ruling), on `ai/cli-home-lifecycle`: `Install-CopilotAtelier -IncludeCopilotCliHome`, test-first, three independent reviews, each fixed (the second found
  that the module no longer parsed in Windows PowerShell 5.1, now gated by a QA case; the third made the launcher's write grant opt-in); gate on `871fc2d`
  6,498 passed, CI green on three systems. Two paid sweeps from the owner's standard account: grader v2 (10.38 USD), then grader v3 with the home's
  `instructions` link granted (12.21 USD): B1 to B4 and B6 to B8 passed, B7 5 against 0, B5 4/5; receipt `946f099`.
- **2026-12-15**: Brief 07, the paid behavioral cases B1 to B8 of the Copilot CLI variant (`software-engineer`, owner's yes, no cap, owner's
  rulings on model, plan, account, and home), merged as #72 (`33bbed6`) on 2026-12-16. 35 runs on CLI 1.0.125, 2.21 USD plus a 0.14 USD
  pilot; rubric and grader frozen first, checked 18 of 18 on scripted transcripts. B1, B2, B6, B7 (5 against 0), and B8 passed 5 of 5; B3 4/5
  (wording), B4 0/5 (`gpt-6.1-sol`, the account's server-managed model, edits through `apply_patch`), B5 0/5 (no lifecycle without the Instructions). New `Behavior` receipt kind.
- **2026-12-13 to 2026-12-15**: Brief 08, the paid evals of `reviewed-learning-inbox` and `changed-file-validation` (16.99 USD), its
  concerns addressed after an independent review (Fail; R08-01 to R08-15) with grader version 2 (user outcomes 15/15 against 10/15 and
  30/30 against 27/30), the harness versioned in `tools/skill-evals`, and the six PS 5.1 failures (KB5143580) fixed test-only; merged
  as #70 (`5a529f4`) and #71 (`1a675c9`), each green on three systems.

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

- The next paid Skill evaluation (brief 08's follow-up) needs the owner's spending decision and a dedicated standard account, since a paid run
  refuses an elevated session: run cfv-008 and the redesigned prompts, apply the SKILL.md edits deferred with it (the inbox's evaluation section, the
  Haiku-driven description fixes), and re-bind provenance. Investigate the receipt diagnostics anomaly (R08-13) first.
- Desktop `CopilotAtelier New\LEDGER.md` keeps the queue's history (01-08 and P2-P20) with
  Decision 0028 gates, dependencies, and duplicate/superseded references; the open prompts
  are in Desktop `CopilotAtelier-handoffs` (start with `00-README.md`).
- Close #49 when you like; its reply is posted, and CI run 43122012334 (the #55 merge) published nothing.
- After brief 21: other machines installed before 7.0.0 keep `COPILOT_ALLOW_ALL` until their user removes it, and until a stable 7.0.0 an update fetches 6.1.0, which sets it again (Prox1 runs `7.0.0-preview0001`); how an interactive session asks before a file edit or a `web_fetch`
  is unmeasured (shell commands are measured); the launcher still binds a CLI option to `-Agent` unless `-Agent` is named, and only stops with a message.
- After brief 09 (details in the handoff `backlog.md`): behavioral cases for
  `troubleshooter` and `software-architect`, and B5 again, are paid; C4 needs an interactive terminal; the VS Code receipt is due again on runtime 1.0.125-1. Every
  full gate leaves 18 `reddit-read-*` and `dump-cookies-*` folders in `%TEMP%`: two tests under `tests/AuthenticatedWebExtraction` never remove theirs.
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
