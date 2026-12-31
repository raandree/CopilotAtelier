---
status: current
last-verified: 2026-12-31
owner: software-engineer
source: current task evidence
---

# Active context

## Current focus

**Brief 22, the least-privilege agents, has a Design Concept: Decision record 0031, `proposed`** (2026-12-31, local branch `ai/least-privilege-agents`): the twelve open agents and Contoso go from 693 to 591 tools. Every working agent keeps web fetch, the integrated browser, the terminal, and its test tools (owner); all lose the cross-chat tools, `useMcp`, and seven Local-only tools; four lose `agent`; Contoso's terminal and handoffs stay as documented residuals.
Threat model of 2026-12-31 (handoff `reports/22-least-privilege-agents.threat-model.md`): it advised against signing off the first version; the removals stand. Decision 0031 is revised from it: the owner accepts RES-1 and RES-2 as Critical (`general-purpose` keeps every removed tool for the six agents with `agent`; two machine-local findings stay in the local report until remediated, because this repository is public), keeps Contoso's handoffs and the runners. Next: the owner's sign-off, then the implementation route (brief 23 or `cycle: full`). Found on VS Code 1.151.1: the Copilot harness ignores `agents:`, hides `disable-model-invocation` agents from delegation, and loads no Prompt files; VS Code removes the Local harness in February 2027 (backlog).

**Brief 21, the Copilot CLI's tool approval, is merged as #75 (`ed74ff2`) and published as `7.0.0-preview0001`** (2026-12-29, green on three systems; Decision 0030): installation, update, and Setup leave `COPILOT_ALLOW_ALL` alone unless `-AllowAllCopilotCliTools`; while it is on at User scope they and Uninstall warn and name the removal command (owner: leave and warn).
The owner keeps 7.0.0 in pre-release because more work comes first (2026-12-30), so the stable 6.1.0 still sets the variable on every ordinary installation and update. Prox1 runs `7.0.0-preview0001`, deployed from it on 2026-12-30; the variable is gone.

**P5, the containment verifier and the ledger appender, is merged** (#40, `6.1.0-preview0012`;
record #41). `Test-RunContainment.ps1` measures, for the one identity it runs as, what the run can
write, reach, and read; `Invoke-LedgerAppender.ps1` is the pinned, append-only, hash-chained ledger
service. Nine reviews are in `docs/SECURITY-REVIEW.md`; the claims shrank where a reviewer showed
them too large (decision 0025). Not done: hook files outside the pinned one, a keyed chain, a second-account
test, and the verifier on POSIX; brief 14 bound `-Revalidate` to the profile's run id (#63). A contained profile
pins hashes and a `hooks.json` that registers only the guard (regenerate it after every deployment).

P2, per-command remote approval, is merged (#38, squash `1c1327e`,
`6.1.0-preview0011`) and live on this machine: a Grant marker the user types in their own
prompt (`[[allow-remote: git push, gh pr create]]`) lets the guard allow each named
operation once, until the next prompt or 15 minutes. The guard stays a hard block, and
`COPILOT_ATELIER_ALLOW_REMOTE` is gone. Decision 0016 holds the final gate, the live
acceptance of 2026-10-13, and the accepted residuals; the Desktop `LEDGER.md` the queue.

**Decision 0028 is merged and released** (#32 to #36 as `6.1.0-preview0005` to `0009`).
Criteria 1 to 20 and 22 to 30 are met; **criterion 21 is not met**, worded as A39 fixes
it, and TBD-2 is carried forward. M-04 (a `.familiarity` name collision) stays open. P8's
base, its missing external eval, and its single review are flagged assumptions; prompt 06c
fixed 2 Blockers and 7 Majors in the eval kit (`docs/SECURITY-REVIEW.md`). The Post-flight
elapsed line is pinned to its own chat's clock (Decision 0024), so one test in
`tests/ContributorProfileHooks.Tests.ps1` squeezes the calibration sentence at 1,400 characters.

## Previous focuses

- **Brief 09, the adapter rollout (2026-12-27 to 2026-12-29).** Merged as #74 (`feb8e04`): `troubleshooter` and `software-architect`, chosen under delegation, each with a Copilot
  CLI receipt of C1 to C3 and no behavioral case; `software-engineer`'s variant byte-identical. The review's two Majors are fixed; the README launcher no longer pre-approves tools,
  untested at runtime (R09-01). Four agents with a block-scalar `description` still do not compose.
- **Brief 20, the Copilot CLI home (2026-12-16 to 2026-12-27).** Merged as #73 (`25fc42e`). Layout A (owner); three independent reviews, all fixed; the README
  launcher's `--add-dir` grant is opt-in (owner), because a granted `-p` run may plant an always-on Instruction nothing reports. Second paid sweep (grader v3,
  12.21 USD): all cases but B5 (4/5) passed, so the CLI client stays `StructurallyChecked`; the SessionStart sentence is aligned (`871fc2d`), unmeasured.

## Environment hazard — scripted bulk writes corrupt file content

Two bulk PowerShell read-modify-write passes over this working tree replaced
whole file contents with a monoalphabetic substitution cipher (`instructions`
→ `nnkteuotnonk`, `applyTo` → `aeelyTo`), 129 files each time. Both were caught
and restored from git; no corruption reached a commit. It is asynchronous: the
script's own byte-exact read-back passed and `git diff` showed it afterwards, so
a verify-after-write loop cannot detect it. Edit through the editor tooling and
treat any scripted bulk rewrite as unsafe; `git grep -l -e nnkteuotnon -e
aeelyTo` detects it.

## Blocked, not deferred

On 2026-09-08 ShellPilot and `Invoke-ShpBatch` are installed, and
`Test-ShpCiReadiness -NonInteractive` reports ready with the existing Copilot
backend. The wiki case used it with candidate-scoped read-only tools and no
browsing, terminal, user tools, or MCP. Its ten paired requests plus one setup
pilot made no Skill loads, writes, or shell calls. Waza and its native extension
are absent; the earlier Copilot CLI check also reported it unavailable.
Brief 08 (2026-12-13) graded two Skills with and without on ShellPilot. The bundled matcher aggregates independent
reviewer verdicts, not investigative actions or candidate-authored PASS text.
Route-selection and twelve trigger-query sets remain unmeasured. ShellPilot's
`-SkillPath` reads a folded `>-` description as `>-`: give it one-line copies.

## Open findings

- **Medium (2026-12-15, brief 07):** B3's and B4's frozen grades understate by reading (B3 5/5, B4 4/5: `doesn't have` is missing from the
  negation list, `apply_patch` from the write tools; B4's model is the account's server-managed `gpt-6.1-sol`, not the CLI's own default); brief 20's
  grader v2 counts both and its CLI home carries the lifecycle and the guard (C5, C6), but B5 itself still needs a paid run. A scratch `COPILOT_HOME` does not sign the CLI out (it falls back
  to `gh`); the runtime suite now asserts it runs signed out and without the calling chat's `COPILOT_*` variables. `--sandbox` is unsupported on
  this host (every shell command fails); the CLI's path check reads command text only (a built path passes). Review: R07-01 to R07-13 fixed, R07-14 in brief 20.
- **Medium (2026-12-15, brief 08 review):** grader version 2 was revised after the runs were read, so iteration 1 is not a held-out measurement of
  it; scripted poles in `tests/SkillEvalGraders.Tests.ps1` fix it before the next paid run. 35 of 70 receipt checks of `changed-file-validation` record
  a diagnostic count of 1 with an empty list marked truncated on Passed checks (R08-13); not graded, cause unknown.
- **Resolved on a branch (2026-12-15):** the six Windows PowerShell 5.1 test failures came from the security update of 2026-12-13 (build 26100.34034,
  KB5143580): 5.1 no longer searches its working directory when its documents folder does not resolve (closes R12-08 on patched hosts). The verifier
  already asks 5.1; the tests now measure it (`ai/ps51-working-directory-lookup`, `4b3ae7a`, 962 passed, 0 failed).
- **Medium (2026-12-12, brief 06):** VS Code 1.150.0's agent host hands the user-level hooks it collects to SDK 2.0 as host-side handlers (`hooks.enableHostHooks`),
  which the runtime suites do not stage; a live inert push in its chat was denied. Since #68, 82 of the 84 runtime cases pass here (CLI 1.0.125); 2 receipt re-checks skip.
- **Residual (2026-11-14, brief 18, #65):** `HookContract` reads a pinned line only up to the pin and for a later
  `PSModulePath`, so six hand edits after it pass (R18-09; keep the `-Command` text as shipped); VS Code's outer 5.1 finds `powershell` through
  a module when `PATH` lacks it; the host's environment, a writable `$PSHOME`, bare `powershell` and `pwsh` stay open; CI green on all three systems.
- **Residual (2026-11-14, brief 14, #63):** by design, a sink-and-head writer still forges a run's ledger (the chain is not
  keyed), a reused run id is not told apart, and only the operator's own `-Revalidate` binds against a controller passing another run's evidence.
- **Residual (2026-11-14, brief 12, #62):** a Pass of `WritableRoots` describes the state at the check
  (brief 18 closed R12-02 and R12-08 for the hook lines); the rename of `Documents` through the profile folder, the registry and `USERPROFILE`
  re-point, `WRITE_DAC` and `WRITE_OWNER` on a place, and modules inside a place are not judged; POSIX green on CI since the relay-row fix.
- **Residual (2026-11-14, brief 16, #60):** RR03-01 to RR03-04 are fixed; by instruction only, a caller without an explicit
  `agents:` list (VS Code's built-in Agent), or an agent-host agent holding `agent` while `infer: false` is unverified, can still run `quarantined-reader`
  by name, and its file tool reaches `auth-state/`. Owner's follow-ups (handoff `backlog.md`): a hook that denies that call, a session-start note without
  the Memory Bank line for the reader, and option 2 (encrypt `auth-state/`).
- **Residual (2026-11-14, brief 17, #61):** a receipt edited together with its `Observation` still passes every test that
  runs without the runtimes (consistency, not provenance: only a run at its version refutes it); the allow-lists bound `software-engineer` only.
- **Minor (2026-11-13, review R11-01):** at least 26 exception texts of the containment verifier (20 into its evidence), the event
  names of hooks.json and the grants root still pass unrelayed; briefs 11 and 12 closed the hook check's and `WritableRoots`' texts.
- **Low (2026-11-12, review R04-14):** six private SHA-256 hex helpers in `source/` and the copied SDK lookup in two runtime suites
  could share one helper each; deferred by the owner.
- **Medium (2026-11-12):** VS Code Local chats are not probed for the hook input of Skill and file tools: their tool names, payload,
  and `matcher` handling are unverified (Copilot Chat 0.74.0 shows no matcher handling near its hook code).
- **Critical (2026-12-31, threat model of Decision 0031):** every agent that
  holds `agent` reaches VS Code's built-in `general-purpose`, whose tools
  include the GitHub MCP write tools, GitKraken `git_push`, Playwright and Azure
  MCP, `get_session_context`, `send_message`, and computer use; `agents:` bounds
  nothing in the Copilot harness. Two machine-local findings of the same
  threat model (one Critical, one High) are recorded only in the local handoff
  report until remediated.
  Twelve open agents hold the trifecta by role; Contoso's terminal and handoffs stay outbound.
  Decision 0031 removes declared tools, not this reach; the owner accepted RES-1 and RES-2 as Critical on 2026-12-31.
- **Major:** `career-coach` (35,672 chars), `research-analyst` (43,376),
  `security-reviewer` (43,772), and `technical-writer` (35,018) exceed GitHub's
  30,000-character Custom agent prompt limit. The new test prevents growth; the
  separate Session handoff owns the refactor below the limit.
- **Major:** every profile omits `target` but declares a VS Code model-priority
  array and mostly VS Code-qualified tool IDs. Copilot CLI documents one model
  string plus CLI tool names; product-specific profiles or a shared compatible
  subset remain open.
- **Medium:** Security Reviewer and Technical Writer delegate research to the
  full `research-analyst` profile, and twelve agents expose `browser` while only
  Software Engineer carries an explicit ephemeral-loopback,
  shared-authentication, and user-confirmation contract.
- **Medium:** the only executed agent behavioral evals are brief 07's B1 to B8 of the Copilot CLI variant of `software-engineer`;
  for every other agent and client the semantic tests catch structural regressions only. Under Windows PowerShell 5.1,
  `Get-FileHash` is unresolvable inside a script invoked from a Pester `It`,
  which the untouched `MemoryBankRoleMigration` suite reproduces — a harness
  anomaly, not a code defect.
- **Low:** three test files parse agent frontmatter with independent regular
  expressions; one shared `powershell-yaml` parser plus malformed nested
  fixtures would reduce false greens. The deployment review's M1-M5 and L1-L6
  are approved on the verified scope; macOS and live cloud sync stay disclosed.

## Carried forward

`Invoke-MemoryBankRouteSelectionEval.ps1` has offline `Prepare` and `Grade`
modes covering prompt isolation, label leakage, fallback, strict shape,
reliability aggregation, and failure accounting. The first stage infers routes
and fallback only; the resolver still receives human labels. Context cost,
latency, and answer quality under routed versus full loading remain unmeasured,
and no precision floor is set. `WindowsAccessControl` slots 1 and 2 use the
older ink-variant reading of dark/light; `brand-logo-system` integration was
measured on one project only; and the `skill-creator` description edit remains
unproven — train reached 100 % while validation fell.

## Next step

1. P2 is merged and already live here. Optional: one short live re-check of the shipped
   guard (`E94968A0…`) in a new chat; the acceptance of 2026-10-13 ran on the earlier
   `B6DFAD99…` (a push without a marker is denied; with `[[allow-remote: git push]]` one
   push runs). P5 removed the last mentions of `COPILOT_ATELIER_ALLOW_REMOTE` from the
   controller agent (the security lint names the rule `ObsoleteRemoteOverride`).
2. The owner checks in a new chat that a prepared `git push` ends with a code block and no
   dialog (P3); agents cannot push, and refreshing `~/.copilot` is the owner's.
3. The owner's queue is `C:\Users\install\Desktop\CopilotAtelier-handoffs` (start with `00-README.md`). Brief 19 published the stack
   (#59 to #65). Left to the owner: re-pin any containment profile on another machine (verifier `32558cf0…2842`, appender `f55e163b…0572`,
   `hooks.json` `ed05f232…cb14`, asset `e553312e…1eec`; `schemaVersion` 2, a new `runId` each run), the live checks in a new chat, Prox1's
   machine `PSModulePath` and `PATH`. From briefs 03 and 16: delete
   any leftover `extracted\all-cookies.json`, copy the changed Reddit files into `CareerAuthBrowser`, delete `auth-extract.prompt.md` or keep
   `reddit-read` out of it, and check `reddit-read` and the reader's own chat live. Then close #49 and route R11-01 and the other P5
   follow-ups (`docs/SECURITY-REVIEW.md`). `ai/travel-photo-diary-skill` exists only on the other machine.
4. A further eval run needs a new amendment, TBD-11 closed with source and date,
   the owner's term file, and a freeze digest recorded outside the kit
   (`docs/SECURITY-REVIEW.md`, *Before the next freeze*; A34, A38); none is authorized.
5. Recommended to the owner, not required: update PowerShell 7 on RAANDREE3 from
   7.6.1, and delete the empty scratch folder on Prox1 (its profile entry,
   registration, and files were removed on 2026-10-08). Never set the
   summarization threshold below about 1.3 times the base prompt (*Compactions*).
   Optional: report upstream that the GitHub hooks reference describes the exit-2
   stdout merge without its `hookSpecificOutput` condition.

Still open from earlier work (Open work in `progress.md`): the live agent-host
`#web/fetch` check and the duplicate Instruction loading in Copilot SDK chats.
