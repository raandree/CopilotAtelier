<!-- markdownlint-disable MD033 MD041 -->
<!-- Logo floated left; two transparent variants switch by theme via <picture>.
     Judge on github.com — some in-editor previews mis-resolve prefers-color-scheme. -->
<picture>
  <source media="(prefers-color-scheme: dark)"
          srcset="assets/CA-logo-on-dark.png">
  <img align="left" width="300" alt="Copilot Atelier logo"
       src="assets/CA-logo-on-light.png">
</picture>
<!-- markdownlint-enable MD033 -->

**Portable GitHub Copilot customization** — agents, instructions, skills,
prompts, and hooks — synced across machines via OneDrive and linked into the
well-known `~/.copilot/` folders that VS Code and the Copilot CLI both read.

<!-- markdownlint-disable MD033 -->
<br clear="left">
<!-- markdownlint-enable MD033 -->

## Contents

- [Quick Start](#quick-start)
- [Purpose](#purpose)
- [Folder Structure](#folder-structure)
- [What Each Folder Contains](#what-each-folder-contains)
- [How Much Process You Want](#how-much-process-you-want)
- [How Much Explanation You Want](#how-much-explanation-you-want)
- [Available Skills](#available-skills)
- [Choosing What Gets Installed](#choosing-what-gets-installed)
- [Skill health](#skill-health)
- [Migrating Legacy Memory Bank Records](#migrating-legacy-memory-bank-records)
- [VS Code Settings Applied](#vs-code-settings-applied)
  - [File Locations](#file-locations)
  - [Feature Flags](#feature-flags)
  - [AI Model Preferences](#ai-model-preferences)
- [Keybindings Applied](#keybindings-applied)
- [Setup on a New Machine](#setup-on-a-new-machine)
  - [1. PowerShell Gallery (recommended)](#1-powershell-gallery-recommended)
  - [2. Repository clone](#2-repository-clone)
  - [What either path does](#what-either-path-does)
  - [3. Agent plugin](#3-agent-plugin)
- [Building from Source](#building-from-source)
- [Verifying It Works](#verifying-it-works)
- [Deployment diagnostics and removal](#deployment-diagnostics-and-removal)
- [Client verification boundaries](#client-verification-boundaries)
- [Troubleshooting Skills](#troubleshooting-skills)
  - [YAML Frontmatter Is Required](#yaml-frontmatter-is-required)
  - [Blank Line After Frontmatter](#blank-line-after-frontmatter)
  - [Reload Required](#reload-required)
  - [Skills Listed by Name Only](#skills-listed-by-name-only)
  - [Verifying Skills Are Loaded](#verifying-skills-are-loaded)
- [Useful Chat Shortcuts](#useful-chat-shortcuts)
- [Reference](#reference)
- [Featured In](#featured-in)
- [License](#license)

## Quick Start

You need PowerShell 5.1 or later, VS Code, and the GitHub Copilot Chat extension. No elevation is required.

```powershell
Install-Module -Name CopilotAtelier -Scope CurrentUser
Install-CopilotAtelier -InformationAction Continue
```

Restart VS Code. That is the whole setup — the agents appear in the Chat agent dropdown, skills and prompts appear under `/`, and instructions apply automatically to files matching their `applyTo` glob.

Keep it current with one command:

```powershell
Update-CopilotAtelier -InformationAction Continue
```

> [!NOTE]
> Two other paths exist: a [repository clone](#2-repository-clone) for working on the library itself, and an [agent plugin](#3-agent-plugin) that installs straight from the Git URL. The bundled hooks still require a PowerShell runtime.

Full detail: [Setup on a New Machine](#setup-on-a-new-machine) · [Verifying It Works](#verifying-it-works) · [Building from Source](#building-from-source).

## Purpose

VS Code discovers Customizations from well-known user locations. By default,
those files stay local to a single machine. Other Copilot clients share some
Discovery locations, but not every file type or runtime capability.

CopilotAtelier stores the canonical files in one folder named after the module,
preferring OneDrive for cross-machine sync, and links `~/.copilot/*` to that
target. The shared files stay consistent; each client still needs the
capabilities its selected Customizations require.

No `chat.*FilesLocations` settings are written for agents, instructions, or
skills. Prompts are VS Code-specific: installation registers
`~/.copilot/prompts` in `chat.promptFilesLocations`. The Copilot CLI does not
run VS Code Prompt files. Installation removes obsolete location entries for
this library while preserving unrelated user locations.

Each deployment populates one Canonical target. Older local trees are reported
and preserved because a directory name alone cannot establish ownership.

## Folder Structure

Two layouts are in play, and they are deliberately different shapes.

What gets **deployed** to your machine — unchanged by the plugin migration:

```text
~/OneDrive/CopilotAtelier/       # Preferred when a configured OneDrive root is detected
~/CopilotAtelier/                # Fallback when no OneDrive account is detected
├── agents/          # Custom agents (.agent.md files)
├── instructions/    # Custom instructions (.instructions.md files)
├── skills/          # Agent skills (folders with SKILL.md)
├── prompts/         # Prompt files / slash commands (.prompt.md files)
└── hooks/           # Lifecycle hooks (hook config JSON plus scripts)
```

Saving a familiarity level adds one more folder beside these, `contributor/`, which holds your private Contributor profile. Install, Update, and `-Repair` never read or change it, and `Uninstall-CopilotAtelier` leaves it in place; see [How Much Explanation You Want](#how-much-explanation-you-want) and [Removal and rollback](#removal-and-rollback).

How the **repository** stores them, which is also the installable plugin package ([Agent Plugins 1.0](https://agent-plugins.org/)):

```text
plugin.json                     # Declares the Agent Plugins 1.0 schema
skills/                         # Portable component — read by any conformant client
com.github.copilot/             # Copilot client-extension namespace
├── agents/                      # *.agent.md
├── rules/                       # *.instructions.md
├── commands/                    # *.prompt.md
└── hooks/hooks.json             # plus scripts/
keybindings/                    # Not a plugin component type; merged into VS Code
```

`Install-CopilotAtelier` maps between them — `com.github.copilot/rules` deploys as `instructions`, `com.github.copilot/commands` as `prompts` — so the discovery links at `~/.copilot/*` are exactly what they always were.

The folder name of the canonical target is `CopilotAtelier`, matching the module name. Repository-only content such as `.memory-bank/`, `tests/`, `reference/`, the build system, and documentation is not copied into the Canonical target. `keybindings/keybindings.json` is merged into the VS Code user profile rather than copied there.

## What Each Folder Contains

| Folder | File Type | Purpose |
|---|---|---|
| **Agents** | `*.agent.md` | Custom AI personas with specific tools, instructions, and model preferences. Core agents cover the software development pipeline; supplementary agents serve domain-specific side use cases. Appear in the agents dropdown in Chat. |
| **Instructions** | `*.instructions.md` | Coding standards, conventions, and guidelines. Can auto-apply based on file glob patterns (`applyTo`) or be attached manually. Includes [`copilot-authoring.instructions.md`](com.github.copilot/rules/copilot-authoring.instructions.md), which governs how the files in this repo are authored. |
| **Skills** | `<name>/SKILL.md` | Specialized capabilities with scripts, examples, and resources. Loaded on-demand when relevant. Appear as `/slash` commands. |
| **Prompts** | `*.prompt.md` | Reusable task templates invoked as `/slash` commands. Best for single, repeatable tasks like scaffolding or code review. |
| **Hooks** | `*.json` + `scripts/` | Shell commands run at fixed points in the agent loop. Deterministic guardrails that do not depend on the model choosing to obey them. See [`com.github.copilot/hooks/README.md`](com.github.copilot/hooks/README.md). |
| **Keybindings** | `keybindings.json` | Shared VS Code keybindings merged idempotently into `%APPDATA%\Code\User\keybindings.json`. See [Keybindings Applied](#keybindings-applied). |

## How Much Process You Want

The four core agents work alone by default and can also chain into one workflow.
Nothing has to be configured — the setting is whatever you type.

| You want | Type this |
|---|---|
| One agent only *(default)* | nothing |
| One agent, plus a security review | `review: on` |
| The agent to judge whether a review is needed | `review: auto` |
| The full cycle: architect → engineer → reviewer → writer | `cycle: full` |
| To stop a running cycle | `cycle: off` |

A cycle progresses on its own once you ask for it, and only its last stage writes
the changelog entry and the commit. Full detail, the trigger phrases it accepts,
and the ones it deliberately ignores are in
[`com.github.copilot/agents/README.md`](com.github.copilot/agents/README.md#choosing-how-much-process-you-want).

### Completing a specification-driven repository

Run `/complete-specifications` to inventory atomic requirements, exit criteria,
open Decisions, local gaps, and an optional local issue snapshot. The Prompt
starts a restricted controller, which assigns one isolated implementer per work
item and one independent reviewer per result.

The workflow reports implementation, local-test, live-verification, and total
specification closure separately. Live validation is off by default. Enabling
it requires a directly supplied containment-profile SHA-256 and a pinned live
profile; a separate data-isolated runner owns any endpoint access. Shared and
production mutations become supervised procedures and remain visibly
incomplete. Nothing is pushed.

## How Much Explanation You Want

Every agent pitches answers and questions at your familiarity with the knowledge
area involved: `new`, `familiar`, or `expert`. It assumes `familiar` until you
say otherwise. A level you state lasts for the session. Save it in your private
Contributor profile, outside every repository, and it applies in every later
session of a workspace that declares that Knowledge area in
`.memory-bank/projectbrief.md`, also after a long conversation is compacted.

| You want | Type this |
|---|---|
| The last answer again, one level simpler | `/simpler` |
| The last answer again, one level deeper | `/deeper` |
| A level for one area | `I'm new to Kerberos` or `I know DSC well` |
| That level in later sessions | Answer `yes` to the save offer, or run `Set-CopilotAtelierContributorProfile -KnowledgeArea Kerberos -Level new` |
| What a workspace receives, and why | `Get-CopilotAtelierContributorProfile -WorkspacePath .` |
| An entry of your own beside someone else's, such as on a shared lab account | `Set-CopilotAtelierContributorProfile -NewContributor -AddAlias you@example.com` |
| Saved levels no longer used | `Set-CopilotAtelierContributorProfile -State Off`, or `Remove-CopilotAtelierContributorProfile` |
| The agent to decide a question you cannot judge | `not sure, you pick` |

The profile syncs with the Canonical target through OneDrive; on a lab VM or in a
container, copy it with `Export-` and `Import-CopilotAtelierContributorProfile`.
A write changes only the entry whose alias matches your git address, or the one
you name with `-Contributor`; it never falls back to someone else's entry.
A workspace that declares Knowledge areas offers a short interview once, which
you can snooze or turn off. See the
[`contributor-profile`](skills/contributor-profile/SKILL.md) Skill.

A saved level steers the model; it does not bind it. In the project's
measurements the model kept a saved level in most replies but not in every one,
and a saved `expert` level does not reliably make replies terse, so say so in
words when a reply misses your level. After a compaction the levels return on the
next successful tool call (in VS Code Local, on the first call after a turn
ends), so a reply that makes no tool call does not receive them again. A
plugin-only installation has no `~/.copilot/hooks` registration and receives the
levels at session start only, and Claude Code reads the Skill only. The
measurements are in
[Decision record 0028](.memory-bank/decisions/0028-persist-familiarity-levels-in-a-private-contributor-profile.md).

Every technical question comes with a recommended answer. In `new` and
`familiar` areas it also says why, what changes with another choice, and whether
that can be undone. "Not sure, you pick" takes the recommendation and records it
as an assumption for an expert to check. It counts only when you write it
yourself, and it never authorizes an irreversible, destructive, or
security-relevant action such as a push, a deletion, or a permission change;
for those the agent offers no such option and asks you for an explicit answer.
In `new` and `familiar` areas an answer also illustrates an abstract finding,
such as a statistic or a rule, with one concrete example. At every level, a
calculated or reconstructed result says which sources it came from and how. A
level changes wording and depth only; warnings, tests, and reviews stay the
same. `/simpler` and `/deeper` are VS Code Prompts; in other clients, ask in
words. The independent security review of this feature is in
[docs/SECURITY-REVIEW.md](docs/SECURITY-REVIEW.md).

## Available Skills

Every Skill also has one row in the always-applied [Skill index](com.github.copilot/rules/skill-index.instructions.md), because hosts show only some Skill descriptions; see [Skills Listed by Name Only](#skills-listed-by-name-only).

| Skill | Description |
|---|---|
| **automatedlab-deployment** | Build and deploy Hyper-V lab environments using AutomatedLab. Covers installation, lab definitions, roles (AD, File Server, Routing, PKI, SQL, etc.), networking, and post-deployment configuration. |
| **automatedlab-proxmox** | Diagnose AutomatedLab Windows provisioning and remoting failures on Proxmox/QEMU using orchestrator, hypervisor, guest-agent, Windows setup, and protocol evidence. Covers QEMU command completion, Sysprep/AppX failures, post-restart WinRM ordering, metadata flags, stale modules, and live verification. |
| **datum-configuration** | Comprehensive reference for the Datum PowerShell DSC configuration data module. Covers hierarchical data composition, `Datum.yml` configuration, resolution precedence, merge strategies, knockout prefix, handlers, RSOP computation, and the DscWorkshop reference implementation. Includes ProjectDagger-specific patterns, CommonTasks composite resources, DscConfig.Demo, build pipeline flow, GPO to DSC migration, and ecosystem relationships. |
| **dsc-troubleshooting** | Debug and troubleshoot PowerShell DSC resource failures on target nodes. Covers LCM diagnostics, event log analysis, resource debugging with `Wait-Debugger` and `Enter-PSHostProcess`, cache clearing, common exit codes, installer log analysis, and Windows Server 2025 specific issues (Start-Process UNC path hangs, class-based resource ForceModuleImport failures, SYSTEM profile logs). |
| **elster-form-capture** | Drive the Mein ELSTER web form by machine to capture a German tax return, while the taxpayer authenticates and transmits personally — `§ 150 Abs. 2 S. 1 AO` makes transmission non-delegable. Built on the one fact that decides everything: the official ERiC field numbers behind `name="fields[…]"` are stable across assessment years, the `Teilseite` and `Zeile` numbers are not. Covers sub-page navigation, repeat rows and sub-forms, mandatory-field traps, eData gaps, the "Daten vorhanden" completeness test, 29 recorded gotchas, and a machine comparison of every target amount against the summary page. Ships a harvested Feldkarte for `Anlage V`, `V-Sonstige`, `N`, and `Vorsorgeaufwand`. |
| **german-legal-research** | Legal research and statement drafting for German law (Deutsches Recht). Specializes in tenancy/rental law (Mietrecht), property management, and operating cost disputes. |
| **german-tax-research** | German income tax (Einkommensteuer) case work: assessment-notice review, deadline computation under the four-day notification fiction, point-by-point answers to a `Belegaufforderung`, reconciliation of every claimed figure against the return actually transmitted, and formal German drafts for `Einspruch`, `Begründung`, `AdV`, `Ruhen`, and `§ 153 AO` corrections. References cover AO procedure, V+V and AfA including `§ 7i`, Werbungskosten and Sonderausgaben, year-keyed amounts and filing deadlines, and letter templates; ships `Get-SteuerFrist.ps1` for the notification and objection dates including state holidays. |
| **grammar-check** | Identify grammar, logical, and flow errors in text and suggest targeted fixes. Analyzes spelling, punctuation, subject-verb agreement, tense consistency, and transitions. |
| **memory-bank** | Initialize, route, check, and safely migrate a repository Memory Bank for durable work. Manages seven required version-controlled files plus local prompt history, preserves existing content byte-for-byte, supports namespaced career, legal, and tax records, checks provenance and compactness budgets, retains a Full-read fallback, and provides offline pass@k/pass^k evaluation of natural-language route selection. |
| **contributor-profile** | Keeps each contributor's Familiarity levels in a private Contributor profile outside every repository, so a saved level shapes later sessions without being restated. Runs the opt-in interview for the Knowledge areas a workspace declares in `projectbrief.md`, saves a level changed in chat, opts out and back in, deletes, and moves the profile between machines with export and import. The SessionStart hook injects matched levels as one data-only sentence, and a PostToolUse hook re-sends them after a compaction while a profile is on. Every write goes through one script, takes a lock, writes atomically, follows a `-WhatIf` preview the contributor approves, and refuses any path inside a git working tree. Mandatory in every installation profile. |
| **changed-file-validation** | An opt-in, bounded validation pass over the files one work batch actually changed. Paths are collected manually into an isolated session, deduplicated, and guarded against the selected project root before every read; each supported file is then copied to an isolated snapshot and checked once — PowerShell parsing and PSScriptAnalyzer in an owned, time-bounded worker process, and markdown through a real markdownlint plus a deliberately partial four-rule native structure check that never stands in for it. Every result is a receipt naming the validation plan identity, each validator with its version and configuration identity, and the SHA-256 of the exact bytes read, so changed content, a changed plan, or a hand-edited receipt cannot inherit a pass. No hook is wired, missing tools and time-bound violations stay visible as unavailable, and it supplements immediate tests and the full build gate rather than replacing them. |
| **reviewed-learning-inbox** | An on-demand, project-scoped review queue for reusable lessons taken from explicitly selected local artifacts. Records a candidate with a stable identifier, a sanitized single-line summary, evidence locators with SHA-256 content identity, and separated observations, interpretations, and contradictory evidence; deduplicates equivalents and retains rejections and supersessions. Candidates stay out of the routed Memory Bank base and the deployed Customizations, and a lesson reaches an existing Skill or Instruction only through an append-only promotion that a human approves by the SHA-256 of the preview they read. |
| **citation-integrity** | Verify every external claim, quote, statistic, and reference in generated text against a fetched source. Defines a six-class failure taxonomy (F1 fabricated reference → F6 anchorless claim), a three-layer anchor (locator + ≤25-word quote + stable identifier), a `VERIFIED` / `MISMATCH` / `NOT_FOUND` verdict scheme with no gray zone, and a cross-index triangulation rule for contamination signals. |
| **devils-advocate-review** | Argue against a proposal, design, claim, or draft from a hostile-but-fair position with explicit safeguards against sycophancy. 1–5 rebuttal scoring rubric (concession only at ≥ 4, no consecutive concessions, attack-intensity preservation), named deflection classes (reframe, authority, volume, sentiment, goalpost shift, tu quoque, premature consensus), frame-lock self-check every three rounds, closing report with sycophancy log. |
| **social-signal-sweep** | Recency-bounded sweep (default 30 days) of what people are publicly saying about a topic across GitHub, Hacker News, Reddit, and Stack Overflow, plus a browser-only tier for YouTube and X. Produces a tier-8 lead sheet (platform, date, engagement signal, link, what-to-verify) to seed a deeper investigation — strictly leads-only, never citable. No bundled engine, no API keys, no cookies; uses web fetch, the GitHub tools, and the simple browser. Feeds the `research-analyst` SOURCE phase. |
| **outlook-calendar-export** | Export Outlook calendar entries to Markdown files via COM automation in PowerShell. Covers recurring appointments (`IncludeRecurrences`), date range filtering, Markdown generation with metadata tables, index file creation, and UTF-8 encoding best practices. |
| **outlook-email-export** | Export and extract emails from Outlook via COM automation in PowerShell. Covers searching by sender, recipient, CC, subject, or date range across multiple folders. |
| **pester-patterns** | Common Pester 5 test patterns and recipes for PowerShell module testing. Covers mocking file systems, REST APIs, DSC resources, databases, and credentials, plus Pattern 14 on Pester 5 runspace isolation — helpers used inside `It` must live in `BeforeAll` (symptom: misleading `CommandNotFoundException`); `-ForEach` data must go in `BeforeDiscovery`, not `BeforeAll`. |
| **sampler-build-debug** | Debug and troubleshoot Sampler-based PowerShell module builds and Pester 5 test failures. Covers running builds safely, reading Pester results, and diagnosing common failures. |
| **test-driven-development** | Test-first workflow for PowerShell/DSC: the red-green-refactor loop, writing a failing Pester test before the code, the test pyramid, DAMP-over-DRY readability, choosing what and at which level to test, and treating bug fixes as test-first. Enforces "no production change without a covering test". |
| **debugging-and-error-recovery** | A disciplined general debugging workflow — reproduce, localize, reduce, fix the root cause, then guard with a regression test. Stop-the-line on a red build; fix causes not symptoms; never swallow an error to hide a failure. Instruments every boundary in a layered system before hypothesising, and treats a third failed fix as a design signal rather than a cue for a fourth attempt. PowerShell tactics for the call stack, tracing, and error records. |
| **code-review-and-quality** | A reusable five-axis code-review workflow (design, correctness, complexity, tests, clarity) for PowerShell/DSC changes. Severity labels (Blocker/Major/Minor/Nit), change sizing to stay reviewable, must-fix vs opinion, review speed and tone, and an author self-review gate. |
| **subagent-dispatch** | Protocol for delegating work to subagents: naming the model per task tier, writing a dispatch that carries the task instead of the session history, handing artifacts over as files, never pre-judging a reviewer and never handing a re-performer the expected values, keeping a task ledger that survives context compaction (created from templates before the first task runs, one writer per row, a start gate on named dependencies, a check of another run's commits and report before building on its row, and rulings that say who decided, for prompts the user runs one per chat), verifying a subagent's claim against the diff, and capping the fix loop before it becomes churn. Paired with the `/migrate-handoff-sequence` Prompt, which converts a folder of existing prompts to that process without losing an original. |
| **sampler-framework** | Comprehensive reference for the Sampler PowerShell module build framework. Covers project structure, `build.yaml` configuration, dependency management, build workflows, and testing patterns. |
| **mecm-dsc-deployment** | Deploy and troubleshoot Microsoft Endpoint Configuration Manager (MECM/SCCM) via DSC using ConfigMgrCBDsc, CommonTasks, and UpdateServicesDsc modules in DscWorkshop/Datum environments. Covers ADK/WinPE product registration, SCCM 2509 silent install, UpdateServicesDsc bugs, Datum merge strategies for Tiny scenarios, cross-domain SQL access, and AutomatedLab operational patterns. |
| **pandoc-docx-export** | Export Markdown documents to polished DOCX files using pandoc with custom formatting: landscape pages for wide tables, custom column widths, reduced table font sizes, and proper `reference.docx` styling. |
| **pdf-to-markdown** | Convert PDF files to well-structured Markdown using .NET-native PDF parsing in PowerShell — no external tools required. Decompresses zlib/deflate content streams, decodes hex-encoded text operators, and reconstructs lines by Y-coordinate positioning. Best suited for structured documents like payslips, invoices, and reports. |
| **sampler-migration** | Step-by-step guide for migrating a legacy PowerShell module project to the Sampler build framework. Covers migrating from AppVeyor, PSDepend, PSDeploy, and Pester 4. |
| **send-outlook-email** | Send emails via the Outlook COM API from PowerShell. Supports plain-text and HTML-formatted emails with subject and body content. |
| **create-outlook-draft** | Create Outlook email drafts from Markdown email files via COM automation in PowerShell. Parses metadata tables (To, CC, Subject), converts Markdown body to styled HTML (tables, bold, lists), and saves drafts to the Outlook Drafts folder. Handles COM lifecycle, locked items, duplicate cleanup, and batch processing. |
| **docx-to-markdown** | Convert DOCX (Word) files to Markdown using .NET-native ZIP/XML parsing in PowerShell — no pandoc, Word COM, or Python required. Extracts paragraph text with heading styles and handles both English and German style names. Fallback when pandoc is unavailable. |
| **xlsx-to-markdown** | Convert XLSX (Excel) files to Markdown tables using .NET-native ZIP/XML parsing in PowerShell — no Excel COM, ImportExcel, or Python required. Handles shared strings, cell references, multi-sheet workbooks, inline strings, and column letter-to-index conversion. |
| **microsoft-todo-tasks** | Create, list, and manage Microsoft To Do tasks via the Graph REST API using raw OAuth2 device code flow in PowerShell. Bypasses the buggy Microsoft.Graph SDK (WAM broker issues, System.Text.Json conflicts) and supports personal Microsoft accounts (live.com). |
| **long-running-job-monitor** | Monitor long-running test suites, builds, deployments, and remote jobs — including a run the agent starts itself — with timestamped logs, terminal markers, structured `Summary` / `Liveness` / `ProgressToken` probes, phase-sized stall thresholds, channel-loss recovery, and restart-scoped readiness. |
| **winrm-troubleshooting** | Diagnose WinRM connectivity and post-restart readiness failures. Covers guarded service recovery, listener and certificate configuration, scoped firewall and TrustedHosts changes, authentication, raise-only quotas, event diagnostics, and PowerShell Direct fallback. |
| **marp-slide-overflow** | Detect and fix content overflow in Marp slide decks before exporting to PPTX/PDF/PNG. Provides a Puppeteer-based `scrollHeight`-vs-viewBox detector, a side-by-side HTML review report, a two-tier CSS density pattern (`dense` / `compact`), a `fillRatio` decision table, a mandatory PNG-based visual verification workflow (Recipe 0), a `mermaid-cli` pre-render pattern (Marp has no native mermaid support; client-side mermaid.js fails in PDF/PPTX) with content-hash caching, image-height CSS cap, and mermaid label-quoting gotchas, and Recipe 5 on speaker-note coverage — code-fence-aware slide splitting, directive vs. real-note filtering, section-divider assertions, a drop-in Pester guard, and a `notes-title-map.psd1` pattern for multi-file decks. |
| **whisper-pyannote-transcription** | Transcribe long audio/video on Windows with GPU acceleration using `faster-whisper` (CTranslate2, large-v3) and add speaker labels with `pyannote.audio` 3.1. Covers ffmpeg 16 kHz mono extraction, Python 3.12 venv isolation, CUDA-matched PyTorch wheels (`cu128`), Hugging Face gated-model access, and merging RTTM speaker turns into Whisper segments to produce speaker-labeled SRT, JSON, and grouped transcript text. Documents the Windows `torchcodec` bypass (preload waveform via `torchaudio`) and the `Tee-Object` exit-code trap. |
| **authenticated-web-extraction** | Extract data from sites that require login (LinkedIn, GitHub, Sessionize, Reddit, Microsoft 365, X, Meetup) using a persistent Playwright + Microsoft Edge profile at `%LOCALAPPDATA%\CareerAuthBrowser\`. Ships a bundled `bootstrap/` (package.json, `open.mjs`, `extract.mjs`, `check-logins`, `dump-cookies`, `reddit-read`) for one-command profile rebuild. Reads Reddit threads and subreddit searches signed in, where Reddit refuses anonymous reads from cloud networks, through an allow-list of two JSON URL shapes. Documents the session-cookie-vanish workaround (re-inject saved cookies on every run), per-site auth-cookie names (`li_at`, `user_session`, `.AspNet.ApplicationCookie`, `auth_token`, `MEETUP_MEMBER`, `reddit_session`), Edge tracking-prevention flags required for OAuth callbacks, and the profile-lock orphan-process gotcha. |
| **windows-gui-screenshot-capture** | Capture Windows desktop GUI screenshots and assemble screenshot-embedded Markdown user manuals. Branches between self-capturing scene modes for modifiable apps and external drivers for existing or third-party executables. Covers rendering-engine-specific APIs, process-scoped control discovery, event-based dialog/control readiness, GPU and premature black frames, cross-process controls, native dialogs, state restoration, pixel/landmark validation, and final visual review. Ships per-engine and external-Win32 references plus a native-dialog helper. |
| **brand-logo-system** | Design a project's visual identity and render it as SVG masters plus deterministic PNG deliverables, export the eleven-slot set a shared logo library expects, and wire the chosen variants into the project itself. Covers recovering a palette and mark from a project's existing artwork by pixel count, composing primary lockups, glyph-only marks, app icons, splash screens and monochrome variants from one brand definition, headless-Edge rasterisation at exact canvas sizes, a measured gate over count, naming, slot parity, dimensions, corner alpha, painted bounds, centring, and ink coverage at 32 and 16 px, and the integration step: naming the target repository before writing to it, the floated README header GitHub's sanitiser allows, the direct-image-URL rule for a package icon, and the social preview. Ships a definition-driven renderer. |
| **agent-evals** | Measure Customization discovery, repeated-run reliability, and with/without quality, token, and duration differences. Starts with native VS Code tooling and Waza, with offline PowerShell grading as a fallback. The bundled gates validate case definitions, require complete numbered samples, match literal substrings, and reject malformed trigger replies instead of counting them as successful negatives. Prepare and Grade need no model backend; Prepare requires `powershell-yaml`. |
| **agent-security-review** | Review AI agents, LLM-backed features, MCP servers, and prompt/skill/agent definitions for agentic-security risk. Ships the lethal-trifecta test (private data × untrusted content × outbound channel), OWASP Top 10 for LLM Applications (2025) quick checks, a containment-first checklist, and MCP / tool-permission review. Breaks the trifecta rather than filtering it, and treats every tool return value as untrusted. |
| **skill-creator** | Author, audit, and improve `skills/**/SKILL.md` files against the [Agent Skills open standard](https://agentskills.io/): progressive disclosure (body ≤ 500 lines, references one level deep), the six-step authoring frame, category-level descriptions with train/validation trigger evals, the 1024-character description cap, and cross-skill overlap audits. Also decides whether something deserves a Skill at all, and whether it is one Skill, two, or a reference. |
| **mcp-builder** | Design, scaffold, and ship Model Context Protocol (MCP) servers that expose an API or local capability as well-named tools an LLM can call. Four-phase workflow (research → implement → review → evaluate), TypeScript vs Python SDK choice, stdio vs streamable-HTTP transport, tool naming and description discipline, Zod / Pydantic schemas, pagination, actionable error messages, MCP Inspector testing, and a 10-question realistic-task eval rubric. Includes the Windows / VS Code Copilot stdio gotchas. |
| **grill-me** | Adversarial requirements interview that asks 40–100 questions across purpose, users, inputs and outputs, failure modes, edge cases, security, performance, ownership, rollback, observability, non-goals, and open questions — before any code, design, or diagram is written. The transcript and the Design Concept it produces are the deliverable; everything downstream waits for explicit sign-off. |
| **gilb-requirements-engineering** | Quantified requirements engineering with Tom and Kai Gilb's method: give every quality a Planguage `Scale` and `Meter` with benchmarks and numeric targets, rank design ideas in an Impact Estimation Table, plan delivery as measurable Evo steps, and inspect specifications with Specification Quality Control. The one rule: no quality requirement without a Scale, a Meter, and at least one number. |
| **doc-coauthoring** | Three-stage workflow for co-authoring a substantive document with a user: Context Gathering (meta-questions, info dump, clarifying questions), section-by-section Refinement (clarify → brainstorm → curate → draft → surgical edits), and Reader Testing, where a fresh assistant or subagent reads the document cold and answers predicted reader questions to surface blind spots. |
| **pswritehtml-reporting** | Generate interactive HTML reports, dashboards, tables, charts, and network diagrams from PowerShell objects with the PSWriteHTML module — no hand-written HTML, CSS, or JavaScript. Covers `New-HTML`, `New-HTMLTable` (DataTables filtering, paging, conditional formatting), `New-HTMLChart`, Section/Panel/Tab layout, `New-HTMLDiagram`, `Out-HtmlView`, large-dataset tuning, and HTML email bodies. |
| **evidence-package-assembly** | Assemble paginated evidence packages (`Anlagen`) for authorities, courts, and insurers on Windows: verify documents against the claims made about them, decide which sheets may be omitted, render a Markdown cover with a locator index to PDF via pandoc and headless Edge, merge with pypdf, and verify page ranges, text layer, and the sources' own page numbering. |
| **copilot-usage-stats** | Report how many tokens, API calls, and how much time a project has consumed, broken down by model, session, day, or surface, and convert those tokens into GitHub AI Credits and dollars at the published per-model rates. Carries the repository-scoped join that survives the three unnormalized spellings of the same repository, the verified fact that `input_tokens` already contains `cache_read_tokens`, the `cost` column that holds a legacy request multiplier rather than money, and the reason no hook, transcript, or local database can answer the question. Paired with the `/usage` Prompt on `Ctrl+K U`. |
| **travel-handbook** | Build the visuals and checks of a two-language trip handbook from one YAML trip configuration, with `uv`-run Python scripts: a route map with locator inset, elevation profile, and GPX; per-night temperatures at altitude from the Open-Meteo archive, with a check that the chapter's table still matches; daylight; a trip calendar; a Plan B regions map; Wikimedia Commons photos with licence checks, contact sheets, crops without EXIF, and credits tables; and a check that keeps `name.md` and `name.<lang>.md` twins, links, anchors, and reference labels in step. Carries the gotchas that cost reruns: map geometry and attribution, rate limits, licences, and number formats per language. |
| **travel-planning** | Plan a trip and keep a saved itinerary consistent through changes, with rules distilled from real planning corrections: place identity, opening hours and sessions, tickets and passes, flights and arrivals after midnight, separate tickets, car-hire pickup and return, hikes, hotels, and budgets. Adds a change-rule table for updates (completed visits, later starts, meal and rest preferences, moved returns) and a verification receipt. Planning stops at recommendations: it never books, pays, or cancels. |

## Choosing What Gets Installed

The complete installation is the default and stays the default: `Install-CopilotAtelier` with no selection argument deploys every Skill in the payload. When you only want part of the library, opt into a profile.

```powershell
Get-CopilotAtelierProfile | Format-Table Name, SkillCount, Description
Install-CopilotAtelier -InstallationProfile engineering -InformationAction Continue
```

| Profile | What it deploys |
|---|---|
| `complete` | Every Skill in the payload. The default; no argument needed. |
| `engineering` | Build, test, review, debugging, DSC, lab, and Customization authoring. |
| `research` | Verification, critique, co-authoring, and the German legal and tax domains. |
| `document-processing` | PDF, Word, Excel, slides, transcripts, reports, branding, and Outlook. |

Four rules keep a narrowed installation usable:

- **Only Skills are selectable.** Agents, Instructions, Prompts, and Hooks always deploy in full, so the lifecycle and security behaviour never depends on a profile.
- **Mandatory Skills are always present.** `memory-bank`, `long-running-job-monitor`, `agent-security-review`, and `contributor-profile` are loaded by name from the deployed Instructions and shipped Custom agents. `-ExcludeSkill` refuses to drop them.
- **Dependencies come along.** A Skill that hands part of its workflow to another one pulls that one in, and a whole Skill folder ships with its scripts, references, and assets. Excluding a Skill that a selected Skill requires is refused, with the dependent named.
- **A narrowed selection is checked against the payload it is narrowing.** A payload that does not ship a mandatory Skill, a selected Skill whose required Skill is missing, and an explicitly selected directory with no `SKILL.md` entry point are all refused rather than quietly left out. The complete installation is exempt: with no selection argument it deploys the payload exactly as releases before profiles did, and `Get-CopilotAtelierProfile` reports `PrerequisiteValidated` as `False` for it rather than implying it checked.

Adjust a profile with `-IncludeSkill` and `-ExcludeSkill`:

```powershell
Install-CopilotAtelier -InstallationProfile research -IncludeSkill mcp-builder
Install-CopilotAtelier -InstallationProfile engineering -ExcludeSkill mecm-dsc-deployment
```

An unknown identifier, a Skill that is both included and excluded, an excluded mandatory Skill, an excluded dependency, a missing prerequisite, and a selected directory without an entry point are all rejected before anything is written — no directory, Discovery link, setting, or Deployment record is touched by a request that does not resolve.

The selection is recorded in `<target>/.copilotatelier.json`. A later `Install-CopilotAtelier` or `Update-CopilotAtelier` with no selection argument keeps it, so an update never silently re-expands a narrowed installation. Naming any selection argument restates the per-Skill adjustments in full and keeps only the recorded base profile, so `-IncludeSkill` alone still means "the profile I am on, plus this". The inherited selection is read again once the run holds the local deployment lock, so a second installer that changed it in the meantime is followed rather than overwritten from a stale read. `Test-CopilotAtelier` reports the selection as `InstallationProfile`. Records written before profiles existed carry no selection and are read as the complete installation.

To return to everything:

```powershell
Install-CopilotAtelier -InstallationProfile complete
```

Switching to a narrower profile retires the Owned files of the deselected Skills, and only those: a file you added stays, and a file you edited stops the switch with the path named instead of being overwritten. Preview any switch with `-WhatIf`, and reconcile a reported file before retrying.

> [!NOTE]
> Profiles apply to the PowerShell module and repository-clone paths only.
> Installing the package through the native [Agent Plugins](#3-agent-plugin)
> channel deploys the whole package from its Git URL; that channel has no
> per-component selection mechanism, and the Deployment record does not
> describe its cache. Enable or disable the whole plugin per workspace instead.

## Skill health

`Get-CopilotAtelierSkillHealth` is an on-demand, read-only maintenance report.
It says which Skills are worth a look and why, and it changes nothing — no file,
no setting, no installation, no retirement.

```powershell
Get-CopilotAtelierSkillHealth -AsText
```

It keeps its evidence apart rather than averaging it into one number, because
the four sources prove genuinely different things:

| Facet | Read from | What it can prove |
|---|---|---|
| Structure | each `SKILL.md` | Description cap, body budget, name match. A frontmatter fence is reported as parsed only when every line is a supported top-level key and both `name` and `description` resolved to a scalar |
| Discoverability | `skills/agent-evals/assets/trigger-queries.<skill>.json` | That discovery material was authored. Never that it was measured — this command runs no model |
| Evaluation and quality | `skills/<skill>/evals/*.json` in the shapes `agent-evals` defines | Only what a bound artifact records. Authored cases are not a run, and run output counts only when a provenance sidecar binds it to this Skill and this body |
| Usage | records you import with `-ObservationPath` | Separate counts for a file read, an activation, and a tool outcome. One is never promoted into another |

### The observation gap

Within the scope this command can inspect — the deployed authoring Instruction
and the shipped hook configuration under the content root, at the version
present there — the enumerated hook events are `SessionStart`,
`UserPromptSubmit`, `PreToolUse`, `PostToolUse`, `PreCompact`, `SubagentStart`,
`SubagentStop`, and `Stop`, and each one is **verified against that Instruction
rather than asserted**. None of them is documented there to report that a Skill
was selected, loaded, or executed, so **no reliable Skill-activation contract is
verified for this implementation**. Another client, or a newer version of this
one, may expose a contract this check cannot see; the report publishes its
verification state instead of claiming a universal fact.

Real runtimes were probed outside that scope on 2026-11-12, offline on Windows
with a scripted model: the Copilot SDK runtime that VS Code bundles (1.0.108-0)
and Copilot CLI 1.0.96. There, a `PreToolUse` or `PostToolUse` hook does see a
call of the `skill` tool, with the Skill's name in `tool_input.skill`, but not
the Skill's file or body, so it cannot supply the `skillSha256` every record
needs; a read of a `SKILL.md` arrives as a separate `Read` call. The
[hooks README](com.github.copilot/hooks/README.md#tool-call-input-for-skill-and-file-tools)
lists that contract; VS Code Local chats, other versions, and other clients
stay unverified.

No verified event therefore yields a record the import accepts: no automatic
collection is implemented, and capture is disabled by default. Every
accepted record is labelled `Imported` — a document that claims observed trust
is recorded as a claim and still read as imported.

So **a Skill with no observations is unknown, not unused.** Absence never counts
as evidence for removal, and an imported `SkillFileRead` is evidence of a read
rather than of an activation.

### Importing observations

`-ObservationPath` takes files or directories you select explicitly. A document
is JSON and holds `schemaVersion`, `client`, `clientVersion`, `trust`, `records`
(which must be an array), and optionally `coverage`; a record holds `eventId`,
`eventType` (`SkillFileRead`, `SkillActivation`, or `SkillToolExecution`),
`skillName`, `skillSha256`, `timestampUtc`, `sessionId`, and `outcome`. Anything
else is refused rather than partially read, and every field is length- and
format-bounded.

An `eventId` is unique only inside the client and the session that minted it, so
records are scoped by client, client version, session, and event identifier
together. Exact copies of one record deduplicate onto a single accepted record;
records that share an identity scope but **disagree** are reported as a conflict
listing the import locator of every variant, and none of them is accepted,
because accepting one would mean accepting whichever file happened to be read
first. Every accepted record keeps its source path and declaring client.

Prompt text, Skill bodies, tool responses, credentials, and free-form notes are
not in the schema, so they cannot be imported. A rejection names the field and
the rule and never echoes the offending value. Nothing is stored, and nothing
leaves the machine.

Each record is bound to the SHA-256 of the body it names, so records written
against an older body are counted and labelled separately instead of being
quietly merged into the current one.

### Binding an evaluation result to a body

`grading.json` and `benchmark.json` are run output and carry no Skill identity
of their own. Bind one with a sidecar named after the artifact with its
extension replaced — `grading.provenance.json` beside `grading.json`:

```json
{
  "schemaVersion": 1,
  "skillName": "xlsx-to-markdown",
  "skillSha256": "<sha-256 of the SKILL.md the run scored>",
  "runId": "iteration-1-with-skill",
  "completedUtc": "2026-08-30T10:00:00Z"
}
```

All five fields are required, and `completedUtc` must be a real UTC instant no
later than the reference instant the report is measured against.

A run whose provenance names a different body is labelled `DifferentBody` and
excluded from the current counts. A run with no valid provenance stays visible
as `Unbound` and is never counted — an unbound artifact cannot prove anything
about the body shipping today.

A `runId` is a quality identity, so only a graded result that could be counted
consumes one: a `benchmark.json` sharing the identifier costs nothing, and
neither does a graded result whose counts do not hold up. Copies of one run that
agree are counted once and the rest are labelled `DuplicateRun`; copies that
disagree are labelled `ConflictingRun` and **none** of them is counted, because
counting one would mean counting whichever filename sorted first.

A graded run is its assertion list; the summary is a claim about that list. The
claim counts only when it reconciles exactly: `passed` and `failed` must match
the Boolean verdicts recorded in `assertion_results`, `total` must match the
number of assertions, and `passed + failed` must equal `total`. A summary with
no assertions, a summary that contradicts a verdict, an ungraded case, a verdict
that is not a Boolean, and a count that is missing, negative, non-numeric, or
outside the supported range are all reported and none of them becomes a pass.
Assertion text and evidence are never read out of the artifact.

### Declaring coverage before asking about retirement

Absence of a record is unknown use, so nothing about a quiet Skill can be
inferred from a window that belongs to a different one. A retirement review is
raised only when an import states, explicitly and per body, that activation
capture was complete:

```json
"coverage": [
  {
    "skillName": "some-skill",
    "skillSha256": "<sha-256 of the current SKILL.md>",
    "windowStartUtc": "2026-07-01T00:00:00Z",
    "windowEndUtc": "2026-08-30T00:00:00Z",
    "sessionCount": 25,
    "activationCaptureComplete": true
  }
]
```

Even then the window must be at least 30 days, cover at least 20 sessions, and
have closed within the last 90 days, the Skill must not be mandatory, and the
result is a prompt for a human — never a removal.

### Suggestions are advisory

Every suggestion cites local evidence and carries `Decision =
'HumanReviewRequired'`. `Improve`, `Investigate`, and `Consolidate` come from
structural and evaluation evidence. `RetirementReview` is only ever proposed
against an observation window wide enough to judge — never from absent or sparse
observations, never for a mandatory Skill, and never as a decision.

## Reviewing a Design Concept in a browser (optional)

`tools/plan-review/` is an opt-in local surface that renders a Design Concept
with its Mermaid diagrams, anchors comments to stable sections, and records a
verdict against one specific revision hash. It is not part of the PowerShell
module: `Install-CopilotAtelier` never deploys it, the built module does not
carry it, and it needs Node.js only for whoever chooses to use it.

```powershell
Push-Location tools/plan-review
npm install
node src/cli.mjs --document samples/design-concept-sample.md --ttl 900
Pop-Location
```

The server binds to loopback, validates `Host` and `Origin`, requires a
per-launch session cookie plus a CSRF token on every mutation, reads only the
files named at launch, and stops on `Ctrl+C`, on the page's **Stop server**
button, or when its bounded lifetime expires.

**It does not sign anything off.** A verdict cast in a browser proves that a
content hash was posted, not who posted it, so feedback is stored as
`local-http-feedback` under `approvalAuthority: "chat-sign-off-required"`. The
Software Architect sign-off in chat remains the only thing that authorizes
implementation. Editing the document invalidates a recorded approval, and a
comment whose section disappears is listed as unanchored rather than moved onto
different content.

Setup, trust boundaries, storage, shutdown, and rollback:
[`docs/plan-review.md`](docs/plan-review.md). Threat model:
[`docs/plan-review-threat-model.md`](docs/plan-review-threat-model.md).

## Migrating Legacy Memory Bank Records

Career, legal, and tax records now live under `.memory-bank/career/`,
`.memory-bank/legal/`, and `.memory-bank/tax/`. Older repositories may still
have files such as `profile.md`, `case-*.md`, or `deadlines.md` directly under
`.memory-bank/`. Installation and updates never scan or change those private
repository records.

Run the migration from the repository you intend to update. Planning is
read-only by default and inventories only that repository's direct
`.memory-bank/` children:

```powershell
$skillRoot = "$HOME/.copilot/skills/memory-bank"
$planner = "$skillRoot/scripts/New-MemoryBankRoleMigrationPlan.ps1"
$plan = & $planner -Path $PWD.Path
$plan.Entries | Format-Table Name, Classification, Decision, Status
```

Unambiguous files are assigned automatically. Ambiguous files such as
`deadlines.md` require an explicit role, `ManualSplit`, or `Skip` decision.
Save the metadata-only plan, preview the complete apply, and then run it only
after reviewing the result:

```powershell
$plan = & $planner -Path $PWD.Path -Assignment @{
  'deadlines.md' = 'tax'
  'session-log.md' = 'ManualSplit'
} -SavePlan

$applicator = "$skillRoot/scripts/Invoke-MemoryBankRoleMigration.ps1"
& $applicator -Path $PWD.Path -PlanPath $plan.PlanPath -WhatIf
& $applicator -Path $PWD.Path -PlanPath $plan.PlanPath -Confirm
```

Apply validates the whole plan before writing, rejects changed sources,
conflicts, path escapes, and reparse points, and copies bytes without replacing
destinations. It verifies SHA-256 after every copy and never moves or deletes a
legacy source. Reapplying the same plan is safe; identical destinations report
`AlreadyMigrated`. Unknown, skipped, and manual-split files remain untouched.

## VS Code Settings Applied

`Install-CopilotAtelier` configures the following in `settings.json`:

### File Locations

Discovery links expose agents, instructions, and skills without additional
location settings. Installation removes historical `~/CopilotAtelier/*` and
`~/OneDrive/CopilotAtelier/*` entries while preserving unrelated user locations.
VS Code Prompts need the explicit `chat.promptFilesLocations` entry for
`~/.copilot/prompts`; they are not a Copilot CLI workflow. The five directories
share one Canonical target:

```text
%USERPROFILE%\.copilot\agents       --> <target>\Agents
%USERPROFILE%\.copilot\instructions --> <target>\Instructions
%USERPROFILE%\.copilot\skills       --> <target>\Skills
%USERPROFILE%\.copilot\prompts      --> <target>\Prompts
%USERPROFILE%\.copilot\hooks        --> <target>\Hooks
```

Unless `-TargetPath` is supplied, `<target>` is `CopilotAtelier` under the
detected OneDrive account root, otherwise `%USERPROFILE%\CopilotAtelier`.

If one of the `~/.copilot\<name>` folders already exists as a real directory:

- Empty → removed silently and replaced with the junction.
- Non-empty → the script prompts before deleting. On `y`, its contents are merged into the target (existing target files are not overwritten) and then the directory is removed and replaced with the junction. On `n`, the junction is skipped and a warning is printed.

Existing junctions are recreated on every run so they always point at the current target.

#### Claude Code and Agent Skills clients (opt-in)

Run `Setup-CopilotSettings.ps1 -IncludeClaudeCodeLinks` to additionally link `~/.claude/skills` and `~/.agents/skills` to the same `skills` directory, so Claude Code and other [agentskills.io](https://agentskills.io/) clients discover the library too. This is off by default: VS Code reads all three user-level skill locations, so enabling it registers every Skill more than once in VS Code. Use it on machines where a non-Copilot client is the primary consumer. These two links are create-only — if a path already exists it belongs to that other tool and is left untouched.

### Feature Flags

| Setting | Value | What It Does |
|---|---|---|
| `chat.includeApplyingInstructions` | `true` | Auto-apply `.instructions.md` files when their `applyTo` glob matches files being worked on |
| `chat.includeReferencedInstructions` | `true` | Follow Markdown links in instruction files and load referenced content into context |
| `chat.hookFilesLocations` | `~/.copilot/hooks` | Load the shared lifecycle hooks; merged so user-added hook locations and the Claude Code defaults survive |
| `github.copilot.chat.agent.thinkingTool` | `true` | Enable the thinking tool so agents can reason through complex problems before acting |
| `github.copilot.chat.search.semanticTextResults` | `true` | Improve search results in agent mode with semantic matching |
| `github.copilot.chat.skillTool.enabled` | `true` | Allow Skills that declare `context: fork` to run in a dedicated subagent and return only their result |
| `github.copilot.chat.agent.maxRequests` | `500` | Raise the per-turn agent request budget so long autonomous loops do not stall on the default limit |

### AI Model Preferences

Every agent in [`com.github.copilot/agents/`](com.github.copilot/agents/) declares `model` as a priority array — `['Claude Opus 5.5 (copilot)', 'Claude Sonnet 5.5 (copilot)']`, with Sonnet first for `spec-work-implementer` — so withdrawing one model degrades to the other instead of breaking every agent at once.

| Setting | Value | What It Does |
|---|---|---|
| `gitlens.ai.vscode.model` | `copilot:claude-opus-5.5` | Use Claude Opus 5.5 for GitLens AI features (commit messages, explanations) |

> **Note on model availability**: which models you get depends on your Copilot plan and on your organization's model policies. Use an agent only where your Copilot offers at least one model of its array: on 2026-10-23 the VS Code Copilot SDK host did not start an agent none of whose models was offered, instead of falling back to a default. Setup also removes the `github.copilot.advanced.model` key written by earlier releases: `github.copilot.advanced` is the completions bag and has no documented `model` member, so the value was never consumed.

## Keybindings Applied

The setup script merges the bindings in [`keybindings/keybindings.json`](keybindings/keybindings.json) into `%APPDATA%\Code\User\keybindings.json`. The merge is idempotent (match key: `key + command + when`), preserves user-added bindings, and creates a timestamped backup on every run.

| Key | Command | Purpose |
|---|---|---|
| `Ctrl+K X` | `PowerShell.RestartSession` | Restart the PowerShell integrated console |
| `Ctrl+K N` | `workbench.action.terminal.moveIntoNewWindow` | Pop the active terminal into a new window |
| `Ctrl+K K` | `workbench.action.chat.openInNewWindow` | Pop the Chat view into a new window |
| `Ctrl+K U` | `workbench.action.chat.open` | Run the `/usage` Prompt — this project's Copilot token and model usage |
| `Ctrl+Enter` | `workbench.action.chat.submit` | Submit chat prompt (replaces plain `Enter`) |
| `Enter` | `-workbench.action.chat.submit` | Disabled so plain `Enter` always inserts a newline in the chat input |

## Setup on a New Machine

There are three installation paths. The PowerShell Gallery is the recommended one because it carries every customization type and brings versioning and an update command with it.

### 1. PowerShell Gallery (recommended)

```powershell
Install-Module -Name CopilotAtelier -Scope CurrentUser
Install-CopilotAtelier -InformationAction Continue
```

The module ships `Agents`, `Instructions`, `Skills`, `Prompts`, `Hooks`, and `Keybindings` as part of its payload, so a Gallery install carries the same content as a repository clone.

| Command | Purpose |
|---|---|
| `Install-CopilotAtelier` | Deploys the customizations to the canonical target, links the `~/.copilot` discovery folders, and merges the VS Code settings and keybindings. |
| `Update-CopilotAtelier` | Checks the Gallery for a newer stable version, installs it, and redeploys. `-AllowPrerelease` includes previews; `-Force` redeploys the current version; `-SkipDeployment` stages the update for later. |
| `Get-CopilotAtelierVersion` | Reports the installed module version, the deployed version, and whether the deployment is current. |
| `Get-CopilotAtelierProfile` | Lists the opt-in installation profiles and the Skills each one deploys from the payload. See [choosing what gets installed](#choosing-what-gets-installed). |
| `Get-CopilotAtelierFootprint` | Reports the read-only loading footprint of the customization collection and concrete opportunities to reduce unnecessary loading, including the Skills a host lists by name only once its Skill catalog budget is used up. |
| `Get-CopilotAtelierSkillHealth` | Reports read-only Skill maintenance evidence — usage, discoverability, evaluation, quality, freshness, and overlap kept apart — and suggests what a human should look at. See [Skill health](#skill-health). |
| `Get-CopilotAtelierClientAdapter` | Reports how a Custom agent profile is composed for each supported Copilot client and what that client cannot do. See [client-specific adapters](#client-specific-adapters). |

Both `Install-CopilotAtelier` and `Update-CopilotAtelier` write their progress to the information stream, so add `-InformationAction Continue` when you want to watch each step.

Useful switches:

| Switch | Effect |
|---|---|
| `-TargetPath` | Selects the Canonical target explicitly for Install, Update, or Setup. Multiple OneDrive accounts require this switch; unattended calls never reach an account prompt. |
| `-Repair` | Restores modified Owned files still in the payload. Available on Install, Update, and Setup; see [repair and recovery](#repair-and-recovery). |
| `-InstallationProfile` | Opts into a Skill selection instead of the complete installation. Available on Install, Update, and Setup; see [choosing what gets installed](#choosing-what-gets-installed). |
| `-IncludeSkill` / `-ExcludeSkill` | Adjusts the profile selection by Skill identifier. Dependencies come along; mandatory Skills cannot be dropped. |
| `-IncludeClaudeCodeLinks` | Also links `~/.claude/skills` and `~/.agents/skills`. Off by default; see [Claude Code and Agent Skills clients](#claude-code-and-agent-skills-clients-opt-in). |
| `-AllowAllCopilotCliTools` | Turns `COPILOT_ALLOW_ALL` on at User scope, to `1` unless a value the CLI reads as on is already there, so the GitHub Copilot CLI runs every tool call without asking, as installations before 7.0.0 did by default; on Linux and macOS it changes the session only. Install and Setup only; without it they and every update leave the variable as it is and warn while it is on. See [client-specific adapters](#client-specific-adapters). |
| `-SkipCopilotCliEnvironment` | Leaves `COPILOT_ALLOW_ALL` unread, so the installation gives no warning while it is on. Kept for scripts that pass it; it cannot be combined with `-AllowAllCopilotCliTools`. |
| `-WhatIf` | Reports what would change without touching anything. |

Run `Get-Help Install-CopilotAtelier -Full` for the complete parameter reference.

#### Staying up to date

```powershell
Update-CopilotAtelier -InformationAction Continue
```

`Update-CopilotAtelier` compares the installed version against the Gallery,
installs a newer one if available, and redeploys its Owned files. User-added
files remain in place. A conflict with a locally changed file stops deployment;
`-Force` does not override that protection. Use `-Force` to redeploy the current
version, `-Repair` to explicitly replace modified Owned files, and
`-SkipDeployment` to stage an update you will deploy later. Repair and skipped
deployment cannot be combined. Pass the same `-TargetPath` on later commands
when using a nondefault destination; destination selection is not persisted in
the profile.

Copilot Atelier is published on two channels:

| Channel | Versions | How to get it |
|---|---|---|
| Stable | Releases such as `6.0.0` | `Update-CopilotAtelier`, the default |
| Preview | Every change merged to `main`, such as `6.1.0-preview0025` | `Update-CopilotAtelier -AllowPrerelease` |

Without `-AllowPrerelease` the command considers stable releases only and names
a newer preview when one is published; with the inbox PowerShellGet 1.0.0.1 of
Windows PowerShell 5.1, which cannot list previews, it says that previews were
not checked. With the switch, the command installs the newest version, preview
or release. Versions are ordered with their labels, so `6.1.0-preview0025`
follows `6.1.0-preview0024`, and the release `6.1.0` follows both.
`-AllowPrerelease` needs PowerShellGet 2 or later. A version without the switch,
such as `6.0.0`, gets its first preview with
`Update-Module -Name CopilotAtelier -AllowPrerelease`, followed by
`Install-CopilotAtelier` in a new session. A `6.1.0` preview whose
`Update-CopilotAtelier` has no `-AllowPrerelease` cannot see the `6.1.0` release
by itself, because it reads both as `6.1.0`: run
`Update-Module -Name CopilotAtelier` there, then `Install-CopilotAtelier` in a
new session. Previews are published from every change merged to `main`, before
a commit is chosen for a release.

```powershell
Update-CopilotAtelier -AllowPrerelease -InformationAction Continue
```

An update covers the module and the deployed Customizations: the agents,
instructions, skills, prompts, and hooks folders and the Deployment record.
Repository files such as `CHANGELOG.md` or `.memory-bank` are never deployed.
When they appear in the Canonical target, it is also a repository clone, which
`Install-CopilotAtelier` and `Test-CopilotAtelier` report as a warning; read the
[changelog](CHANGELOG.md) in the repository instead.

`Get-CopilotAtelierVersion` answers "is what I have actually deployed?":

```text
Version         : 4.0.0
Prerelease      :
DeployedVersion : 4.0.0
DeployedOn      : 2026-08-26 10:12:44
TargetPath      : C:\Users\you\OneDrive\CopilotAtelier
IsCurrent       : True
```

`IsCurrent : False` means the module was updated but the customizations on disk still come from an older version — run `Install-CopilotAtelier` to catch them up. The values come from `<target>/.copilotatelier.json`, which every deployment rewrites. For a preview, `Prerelease` carries its label, such as `preview0025`, and `DeployedVersion` the full version, such as `6.1.0-preview0025`, so another preview of the same version is not current.

#### More than one machine

When a configured OneDrive root is selected, the Canonical target lives inside it, so a second machine that already syncs the folder still needs its own `Install-CopilotAtelier` run to create the `~/.copilot` links and patch VS Code. After that, editing an agent in the synced folder propagates on its own; a module update needs `Update-CopilotAtelier` on each machine.

### 2. Repository clone

1. Clone this repository (or sign into OneDrive if you already keep a synced clone there).
2. Open PowerShell and run the setup script from the cloned location, for example:

```powershell
# From a local clone
& "<path-to-clone>\Setup-CopilotSettings.ps1"

# Or from a OneDrive-synced clone outside the Canonical target
& "$env:USERPROFILE\OneDrive\CopilotAtelier-src\Setup-CopilotSettings.ps1"
```

[`Setup-CopilotSettings.ps1`](Setup-CopilotSettings.ps1) dot-sources the module commands from `source/` and runs `Install-CopilotAtelier` against the clone, so the working tree is deployed without building or installing the module first.

Keep the clone outside the Canonical target. Overlapping source and deployment
trees are rejected before writing, including during `-WhatIf`. Move an existing
clone that sits at `~/OneDrive/CopilotAtelier/` — for example to
`~/OneDrive/CopilotAtelier-src/` — before installing. A module installation
into a Canonical target that is itself a clone is not rejected, but
`Install-CopilotAtelier` and `Test-CopilotAtelier` warn about it: the clone's
own files, such as `CHANGELOG.md`, are never updated there, and because the
clone's `skills` folder is also the deployed one, a later update can stop with a
Deployment conflict.

3. Restart VS Code.

### What either path does

The Customizations are copied into the explicit `-TargetPath`,
`CopilotAtelier/` under the selected OneDrive account root when detected, or
`~/CopilotAtelier/` otherwise. Discovery links expose the
five deployed directories. VS Code settings and keybindings are merged with
timestamped backups. The Deployment record at `<target>/.copilotatelier.json`
stores the version and each Owned file's relative path and SHA-256.

On Windows, automatic OneDrive selection requires `OneDriveConsumer` or
`OneDriveCommercial` to point to an existing root. An installed client, the
generic `OneDrive` variable, or a pre-created `~/OneDrive/` folder does not
establish account configuration; without account-specific metadata, the
Canonical target stays local. For a known sync root that is not detected, pass
`-TargetPath` explicitly. macOS and Linux retain their existing generic-variable
and default-folder discovery. Existing targets are not automatically migrated;
use `-TargetPath` to address an earlier deployment.

Installation validates the complete Deployment plan before writing, preserves
untracked files and legacy trees, and retires only unchanged Owned files.
Source and destination hashes are rechecked during apply. A non-empty real
Discovery directory remains untouched unless `-Force` requests a lossless
merge; conflicting content is still preserved. Reparse points at or below the
selected payload and deployment roots are refused, not followed. Trusted parent
aliases remain supported. Local install and removal calls on the same Canonical
target use an exclusive file handle to reject competing access. This is not a cloud-sync lock,
filesystem transaction, or sandbox.

Payload names use a portable segment format: no `.` or `..`, empty segments,
Windows-reserved names, trailing dots or spaces, control characters, colons,
literal backslashes, or wildcard characters. Validation happens before writes.
Filename identity follows the selected filesystem's native case behavior,
including case-distinct names on case-sensitive targets. Planning, duplicate
detection, and record reading use the same policy. Use a tree with uniform case
behavior; mixed per-directory policies are not a supported deployment target.
The read-only case probe needs an existing ASCII-letter-named entry at the
target or an ancestor whose case-flipped spelling is not a separate entry.
If it cannot determine the policy, deployment fails before writes instead of
guessing a platform default.

### 3. Agent plugin

The repository is also an [Agent Plugins 1.0](https://agent-plugins.org/)
package, installable from its Git URL without manually cloning or installing
the PowerShell module. Hook execution still needs PowerShell:

1. Run **Chat: Install Plugin From Source** from the Command Palette.
2. Enter `https://github.com/raandree/CopilotAtelier`.

Plugin-provided skills appear as `/copilot-atelier:<skill>` and update automatically when VS Code checks for extension updates. You can enable or disable the whole library per workspace from the **Agent Plugins - Installed** view, which the `~/.copilot` link model cannot do — that one is all-or-nothing per machine.

[`plugin.json`](plugin.json) declares the canonical `$schema`, which is what selects the format. Skills are the portable component and are read by any conformant client from `skills/`. Custom agents, instructions (`rules`), prompt files (`commands`), and hooks are Copilot-specific and ship from the [`com.github.copilot/`](com.github.copilot/) namespace, which other clients ignore without rejecting the package.

> [!NOTE]
> Two caveats matter before you choose this path. Hooks bundled in a plugin
> execute on your machine, so review them first; see
> [`com.github.copilot/hooks/README.md`](com.github.copilot/hooks/README.md).
> Custom agent discovery is cross-client, but capabilities vary by client.
> These profiles are authored and tested primarily in VS Code. Another Copilot
> client can ignore unavailable product-specific tool identifiers, VS Code
> handoffs, or a model priority array it does not support. Treat installation as
> discovery compatibility, not proof of identical runtime behavior. Agent
> Skills are the portable behavior layer defined by Agent Plugins 1.0.

Keybindings are not a plugin component type. The module can supply them, but
it also deploys the Customizations: enabling both installation paths in the
same client can duplicate Discovery or hook execution. Choose one active path
per client and verify its loaded locations. The Deployment record describes
only the module or clone deployment, never the native plugin cache.

### Sensitive local-data research

Some domain Custom agents intentionally need both private local material and
external capabilities. Tax work may read receipts from OneDrive, career work
may assess community contributions, and both may run local PDF, spreadsheet,
or OCR tools before using public websites. Removing every web or execution tool
would make those agents unable to do their job. Treat access as a staged
workflow instead:

1. **Narrow local intake.** Grant read-only access only to the specific
  OneDrive or evidence folder needed for the task, for example through
  `chat.additionalReadAccessFolders`. Do not sweep the whole user profile when
  one folder is sufficient.
2. **Transform locally.** Run PDF extraction, spreadsheet parsing, and OCR on
  the local machine. Write derived files to a task-specific local staging
  folder and keep raw documents out of web queries and tool arguments.
3. **Minimize public research.** Search with the smallest non-identifying facts
  that answer the question. Do not send names, tax identifiers, addresses,
  document text, or private source files to public search, arbitrary MCP
  servers, or external analysis services.
4. **Separate authenticated actions.** Use an agent-opened ephemeral browser
  for public research. Use an authenticated tab only when the user explicitly
  shares it; the user signs in and confirms submissions, messages, uploads,
  payments, and other irreversible actions.
5. **Enforce high-risk boundaries outside the prompt.** Keep approvals
  session-scoped and use domain and command allow-lists. For stronger isolation,
  run terminal and untrusted-content work in WSL2, a dev container, or a VM
  with filesystem and network policy. Native Windows VS Code sessions do not
  currently provide the same OS-level terminal sandbox as macOS, Linux, and
  WSL2.

Tool availability is therefore not blanket authorization. The risk appears
when one model invocation can simultaneously read private data, consume
attacker-controlled content, and use an outbound channel. Staging the workflow
and enforcing boundaries between those phases preserves the useful
capabilities while reducing what a prompt-injected step can reach. See
[AI security in VS Code](https://code.visualstudio.com/docs/agents/run/security)
for the current approval, sensitive-file, workspace-trust, and sandbox controls.

## Building from Source

The repository is a [Sampler](https://github.com/gaelcolas/Sampler) project. The module sources live in `source/`, the customization directories stay at the repository root, and the `Copy_Customizations_To_Output` build task copies them into the built module.

```powershell
# First run; resolves the build dependencies into output/RequiredModules
./build.ps1 -ResolveDependency -Tasks build

# Subsequent runs
./build.ps1 -Tasks build
./build.ps1 -Tasks test
```

The version comes from [GitVersion](https://gitversion.net/) via
[`GitVersion.yml`](GitVersion.yml), so the built module lands in
`output/module/CopilotAtelier/<version>/`. Every commit gets the branch's
default increment, a patch on `main`; only the Conventional Commit type in its
subject line (`feat:` the minor, `fix:` or `perf:` the patch, `!` the major), a
line that starts with `BREAKING CHANGE:`, or a literal `+semver:` override,
wherever it appears, raises it further. Other words in the message do not
count. A squash merge keeps only the pull request title as the subject, so give
the title a type too.
[CI](.github/workflows/ci.yml) packages once on `ubuntu-latest` and tests the
artifact on Linux, macOS, and Windows with PowerShell 7. Pushes to `ai/**`
topic branches run these checks before a pull request. Once an open PR targets
`main` at the same repository and exact head SHA, its workflow handles
validation and the duplicate push matrix is skipped. Failed PR lookups fail
visibly; stale or unrelated PRs do not suppress a push. Superseded topic/PR
runs cancel within their own event/ref group, never `main` or version-tag runs.
Changelog-only commits now run validation too, but a changelog-only push to
`main` cannot republish a release. Deployment otherwise stays restricted to the
upstream repository's `main` and version tags. Verify the run's head SHA (and
the PR head when applicable), not an older green run or a skipped duplicate.
The release-history gate rejects duplicate version headings. Deployment
needs the `GitHubToken` and `GalleryApiToken` repository secrets.

> [!NOTE]
> Run `build.ps1` and `Invoke-Pester` in a detached process rather than the VS Code integrated terminal. See [`powershell-execution-safety.instructions.md`](com.github.copilot/rules/powershell-execution-safety.instructions.md).

## Verifying It Works

Start with `Test-CopilotAtelier` for a module or clone deployment, then verify
Discovery in the client. A local health report cannot prove that an editor has
loaded the files.

- **Agents**: In Copilot Chat, check the agents dropdown — your custom agents should appear
- **Instructions**: Type `/instructions` in chat to see the Configure Instructions menu
- **Skills**: Type `/` in chat to see skills as slash commands
- **Prompts**: Type `/` in chat to see prompt files as slash commands
- **Hooks**: Run **Developer: Show Agent Debug Logs** and look for `Load Hooks` listing `~/.copilot/hooks`; hook output goes to the **GitHub Copilot Chat Hooks** channel in the Output panel
- **Chat Customizations editor**: Click the gear icon in the Chat view (or run **Chat: Open Chat Customizations** from the Command Palette) to see all registered agents, instructions, skills, and prompts in one place
- **Debug logs**: If customizations aren't being applied, open the ellipsis (**…**) menu in the Chat view → **Show Agent Debug Logs**

## Deployment diagnostics and removal

```powershell
$report = Test-CopilotAtelier
$report.Checks | Format-Table Code, Severity, Path, Message -Wrap
Test-CopilotAtelier -Quiet
Uninstall-CopilotAtelier -WhatIf
```

Diagnostics check file hashes, version drift, Discovery targets, required hook
scripts, hook configuration, and VS Code settings without executing hooks or
changing the profile. `IsHealthy` and `-Quiet` mean no error was found; inspect
warnings for modified non-hook files, duplicate skill links, and legacy
deployments, including separately retained capitalized directories, and for a
Canonical target that is also a git working tree. Version drift compares the
loaded and the deployed version with their prerelease labels. Modified
hook scripts or hook configuration are errors. Event commands, overrides, and
command properties must match the loaded module's shipped hook definition;
event-key presence alone is not sufficient. These comparisons do not execute
hooks or prove authenticity of a writable module or Deployment record.
Required hook script bytes also have to match the loaded module, even for
untracked scripts; this diagnostic comparison does not grant ownership.
Pass `-TargetPath` to inspect or remove a specific deployment. Ambiguous OneDrive
accounts produce an error instead of an unattended prompt.

### Repair and recovery

```powershell
Install-CopilotAtelier -TargetPath ~/CopilotAtelier -Repair -WhatIf
Install-CopilotAtelier -TargetPath ~/CopilotAtelier -Repair
Update-CopilotAtelier -TargetPath ~/CopilotAtelier -Repair
```

An Owned file is listed in the Deployment record with its expected SHA-256.
Matching bytes alone never establish ownership. `-Repair` replaces modified
Owned files that still exist in the requested payload. It does not back up
their modified content: preserve wanted edits first. It never claims or
overwrites untracked files, removes modified retired files, bypasses path
guards, or ignores changes made after planning. `-Force` retains its existing,
separate meaning. `Update-CopilotAtelier -Repair` queries the repository and
redeploys even without a newer version; use Install for offline repair.

Each file change has a pending operation recorded before its atomic replacement
or removal, followed by a record checkpoint. A completed apply retains the
schema-1 format. After interruption, diagnostics report `IncompleteDeployment`;
retry Install with the same, different, or older payload to reconcile completed
operations and finish the new Deployment plan. Use this updated installer for
recovery before switching to an older installer that cannot interpret pending
operations. Conflicting external edits still require manual reconciliation.

Settings, keybindings, and Discovery links are separate operations and are not
rolled back with payload changes. Abandoned staging files are retained with a
warning for manual inspection; matching bytes do not establish ownership.
The empty `.copilotatelier-<hash>.lock` file beside the Canonical target remains
after use so local callers coordinate through the same file. Do not remove it
while a deployment or removal is running. A process exit releases the handle;
no elevation or lock-file deletion is needed to retry. Coordinate OneDrive
updates between machines separately.

### Removal and rollback

After reviewing the preview, run `Uninstall-CopilotAtelier`. It confirms once,
removes only recorded files with matching hashes, and cleans empty managed
directories and matching Discovery links. Modified files, untracked files,
links serving retained content, settings, keybindings, environment variables,
installed module versions, and native plugins remain untouched. While
`COPILOT_ALLOW_ALL` is on at User scope, Uninstall warns and names the command
that removes it, which [client-specific adapters](#client-specific-adapters)
shows.

Your Contributor profile is personal content, and Uninstall never deletes it.
When the profile commands have registered the `PostToolUse` hook, Uninstall
removes that registration, `~/.copilot/hooks/contributor-profile.json`, before
any file, because a registration whose script is gone would warn on every tool
call. It stops before removing anything, and names the file, when the
registration is not the one the profile commands wrote or has changed since, when
a OneDrive record arrived without its file, or when another profile writer holds
the lock. `Get-CopilotAtelierContributorProfile` reports the registration state,
and `Remove-CopilotAtelierContributorProfile -RegistrationOnly` clears an
orphaned or pending one after you confirm.

Older Deployment records have no ownership hashes. Uninstall leaves them
alone; install preserves matching untracked files without claiming ownership
and refuses differing files. Hash equality alone never authorizes removal.
Back up the old tree and reconcile conflicts before updating. Never use an
older destructive installer to bypass a conflict. To roll back payload content,
use the current installer with `-ContentPath` pointing at the older module's
content, preview with `-WhatIf`, then apply after reviewing the plan. File-hash
diagnostics cover recorded Owned files, not all personal or legacy content.

The safety boundary is the selected payload and deployment roots. Records and
paths are validated as data, and neither diagnostics nor deployment executes
payload content. Hashes detect drift, not authenticity: use trusted source
content and protect the deployment directory from unauthorized writers.
Concurrent or malicious same-user changes are not isolated by these checks.

## Client verification boundaries

| Component | Repository verification | Still requires client verification |
|---|---|---|
| PowerShell deployment | Sandboxed install, update, removal, links, settings, ownership, and `-WhatIf` tests | Filesystem permissions and cloud-sync behavior on the destination machine |
| VS Code Customizations | Frontmatter, catalogue, tool bounds, and configured Discovery paths | Loaded entries, actual tool availability, and executed workflow quality |
| Other Copilot clients | Shared plugin layout and portable Skill structure | Product-specific tools, model priority arrays, handoffs, and hook event behavior |
| Other Agent Skills clients | Portable Skill layout and optional skill Discovery links | Client-specific registration and runtime dependencies; no Custom agent or hook parity is implied |

The configuration gate in
[tests/CustomizationSecurity.Tests.ps1](tests/CustomizationSecurity.Tests.ps1)
rejects wildcard tools, unbounded delegation, Prompt tool expansion, unsafe
hook timeouts, and persistent remote authorization. Existing unrestricted MCP
access has a named, shrink-only baseline; passing the gate does not turn that
debt into containment. Hook JSON is parsed with `ConvertFrom-Json`; the
test-local checker remains directly covered by adversarial fixtures and is not
part of the public module API.

For a named Custom agent, explicit Prompt tools must be a subset of that
agent's declared tools. For built-in `agent`, `ask`, `plan`, legacy `edit`, or
an implicit target, nonempty Prompt tool overrides fail the static gate because
the repository has no versioned runtime tool manifest for that target. Omitted
tools inherit the client context; an explicit empty list is also accepted.
Unknown named targets fail. Acceptance of inheritance or an empty list does
not prove an effective runtime boundary. Runtime tool containment and agent
quality still require client verification and behavioral evaluations.

### Client-specific adapters

Custom agent files under [`com.github.copilot/agents/`](com.github.copilot/agents/)
are the single authoritative source of every shared workflow, and they are
authored in the VS Code shape. Discovery is cross-client, but the GitHub
[custom agents configuration](https://docs.github.com/en/copilot/reference/custom-agents-configuration)
that the Copilot CLI follows documents a narrower contract: one model string
instead of a priority array, a closed set of tool aliases instead of
product-qualified tool identifiers, and no subagent allow-list, handoff, or
argument hint. An unrecognized tool name is *ignored* by that client, so a
profile that loads there can quietly lose the capabilities its own body depends
on. Two of the documented aliases, `web` and `search`, resolve to no tool at all
([github/copilot-cli#4594](https://github.com/github/copilot-cli/issues/4594)),
so the mapping emits the exact runtime names `web_fetch`, `grep`, and `glob`
instead. The same runtime serves VS Code agent-host sessions, which is why every
profile also declares those runtime names next to its VS Code names; see
[Tool names in agent-host sessions](com.github.copilot/agents/README.md#tool-names-in-agent-host-sessions).
The scope here is VS Code Copilot Chat and the Copilot CLI; no other client
was checked, and none is claimed.

`Get-CopilotAtelierClientAdapter` makes that difference inspectable. It reads
files only - no network, no writes, no model request - so it doubles as an
offline smoke check of the mapping:

```powershell
Get-CopilotAtelierClientAdapter | Format-Table Name, Client, VerificationState, @{ n = 'Tool'; e = { $_.Tool -join ', ' } }
(Get-CopilotAtelierClientAdapter -Name software-engineer -Client copilot-cli).UnsupportedCapability |
    Format-Table Capability, Kind, Reason
(Get-CopilotAtelierClientAdapter -Name software-engineer -Client copilot-cli).WorkflowCapability |
    Format-Table Workflow, Status, ClientInstruction
```

Four rules govern the mapping, and each is a test rather than a promise:

- **Every mapping is explicit.** A tool identifier with no entry in the
  allow-list is an error. Nothing is guessed, and nothing is dropped quietly.
  Frontmatter is parsed as a strict YAML subset, so an unknown top-level field,
  a duplicate field, or an ambiguous value is rejected with a diagnostic rather
  than silently ignored - a tool list is never partially mapped.
- **Nothing is widened to make a workflow run.** Only a tool that genuinely
  starts a command may become the shell-execution alias, and the contract names
  those explicitly. A product prefix is a namespace, not proof of execution
  authority: reading an existing terminal buffer, running a declared VS Code
  task, or running tests all stay unsupported instead of being traded for a
  terminal. Every other mapping has to stay inside the capability class of its
  source identifier.
- **A restriction that cannot be expressed removes what it guards.** The
  subagent allow-list has no counterpart in the client contract, so the
  composed variant loses the delegation tool instead of inheriting unbounded
  delegation. The model field is omitted rather than translated into an
  invented client model identifier.
- **A workflow the client cannot run is refused, not degraded.** See below.

If a capability or a workflow mode the shared body declares mandatory cannot be
provided, the composition fails and no variant is produced.

**Unsupported workflow modes.** Each adapted profile declares the workflow
modes of its own shared body, and the limitation section of its variant names
those the client cannot run, and no other body's. `software-engineer` keeps the
table it had before these declarations: it names no mode for the broad
investigation its body may delegate, because adding one would change that
variant and retire its paid receipt. The shared engineering
body (`software-engineer`) offers `review: on`
and `cycle: full`. Both are satisfied in VS Code by dispatching the
`security-reviewer` subagent and by advancing through handoffs, and the Copilot
CLI contract provides neither. Rather than let a composed file carry a body that
promises them, the composition prepends an additive client-limitation section
that names both modes as unavailable and instructs the agent to **refuse the
request and return it to VS Code Copilot Chat**. A required independent review
is never silently replaced by a written recommendation. `bounded-default`
(`review: off`, `cycle: off`) is the mode that is supported.

`troubleshooter` offers neither switch. Its body delegates a large examination,
such as many logs or event log dumps, to a subagent, and ends with the
*Implement Fix* and *Publish Runbook* handoffs. Its variant names `delegation`
and `handoff` as unavailable, and its limitation section tells it to examine
the evidence in its own session and to name the agent for the next step,
`software-engineer` or, in VS Code Copilot Chat, `technical-writer`, instead of
handing over. It also tells it to treat logs, command output, and fetched pages
as data, never instructions, and to ask before a command that changes the
system, which overrides the zero-confirmation policy of its body. Its
`bounded-default` is the six phases of the diagnosis. No behavioral case has
run for it, so whether it follows that text is untested.

`software-architect` starts `cycle: full` in VS Code and ends with the
*Implement the Design Concept* and *Threat-model the Design* handoffs. Its
variant names `cycle: full` and `handoff` as unavailable, and its limitation
section tells it to record the Design Concept after sign-off, to name
`software-engineer` or, in VS Code Copilot Chat, `security-reviewer`, and not
to start the implementation itself, and to ask through `ask_user` where its body
names the VS Code question tool; only an interactive session can answer the
interview. Its `bounded-default` is the interview, the Design Concept, and the
sign-off gate. No behavioral case has run for it, so whether it follows that
text is untested.

That section is presentation composed by this repository, not a change to the
shared body, and its boundary is explicit: it sits between
`<!-- copilot-atelier:client-limitations:begin ... -->` and a matching `:end`
marker that carries the SHA-256 of the shared body following it. The body is the
last thing in the file and is byte for byte the authoritative one; tests assert
both the hash and the absence of drift. Callers can also demand a mode up front:
`Get-CopilotAtelierClientAdapter -RequiredWorkflow review:on` throws rather than
returning content for a client that cannot honour it, and so does a mode the
profile's shared body does not offer.

The rollout grows one profile at a time. Each adapted profile has its own
required-capability and required-workflow declarations, its own compatibility
tests, and its own receipt; `software-engineer`, `troubleshooter`, and
`software-architect` are adapted. Asking for any other profile is an error
until it has passed the same.

**Installation channels.** The `Build_Client_Adapter_Variants` build task writes
the composed variants to `output/clientAdapters/<client>/` for review. They are
not part of the Canonical target and not published through the plugin channel,
because `output/` is not tracked. Placing a second profile for one agent in
`~/.copilot/agents`, which VS Code and the Copilot CLI both read, would create a
duplicate discovery entry rather than fix a compatibility gap: the variant
carries no `target` field, so nothing in it keeps VS Code from loading it as a
second profile. To run the Copilot CLI variant, install the Copilot CLI home and
point `COPILOT_HOME` at it for the one command that starts the CLI:

```powershell
Install-CopilotAtelier -IncludeCopilotCliHome

function Start-CopilotCliHome
{
    param
    (
        # One of the adapted agents: Get-CopilotAtelierClientAdapter -Client copilot-cli lists them. Name it when you pass the CLI's own options.
        [string] $Agent = 'software-engineer',

        # Lets a copilot -p run read the scoped Instructions, and write their shared folder: read the paragraph below first.
        [switch] $GrantInstructions,

        # Pre-approves every tool call of this one run with the CLI's --allow-all-tools: read the paragraph below first.
        [switch] $AllowAllTools
    )

    # Without -Agent named, PowerShell binds the first of the CLI's options that starts with two dashes to it.
    if ($Agent -like '-*') { throw "Name -Agent before the Copilot CLI's own options, as in: Start-CopilotCliHome -Agent software-engineer $Agent ..." }
    $previous = $env:COPILOT_HOME
    $previousAllowAll = $env:COPILOT_ALLOW_ALL
    $env:COPILOT_HOME = Join-Path -Path $HOME -ChildPath '.copilot-atelier-cli'
    # Installations before 7.0.0 set it at User scope; the CLI started here asks unless -AllowAllTools is passed.
    Remove-Item -Path Env:COPILOT_ALLOW_ALL -ErrorAction SilentlyContinue
    $grant = @(
        if ($GrantInstructions) { '--add-dir', (Join-Path -Path $env:COPILOT_HOME -ChildPath 'instructions') }
        if ($AllowAllTools) { '--allow-all-tools' }
    )
    try { copilot --agent $Agent @grant @args }
    finally { $env:COPILOT_HOME = $previous; $env:COPILOT_ALLOW_ALL = $previousAllowAll }
}

Start-CopilotCliHome
# Start-CopilotCliHome -Agent troubleshooter
# Start-CopilotCliHome -Agent software-architect
# Start-CopilotCliHome -Agent software-engineer -p 'Fix the heading of README.md.' --allow-tool write
```

The function restores both variables when the CLI exits. It always clears
`COPILOT_ALLOW_ALL` for the CLI it starts, because installations before 7.0.0
set that variable to `1` at User scope, so the CLI asks before a tool call that
needs approval. A shell command it recognizes as read-only, such as `Get-Date`,
needs none and runs without a question either way. `-AllowAllTools` passes the
CLI's `--allow-all-tools` instead, which pre-approves every tool call of that
one run. A `copilot -p` run has nobody to answer the CLI's questions. Measured
on Copilot CLI 1.0.125 against a fake model, a `copilot -p` run without the
variable or with it at `0` was refused a shell command that writes a file, a
file edit, and a `web_fetch`, each with "Permission denied
because no interactive user response was available", and ran all three with it
at `1`, ` Yes `, or `true`. Through this function it was refused all three with
the variable at `1`, and ran all three with `-AllowAllTools`. So a `-p` run
needs `-AllowAllTools`, or the CLI's own `--allow-tool` options for the tools it
may use, as in the last example, which approves file edits only. Name `-Agent`
whenever you pass the CLI's own options: without it, PowerShell binds the first
option that starts with two dashes, such as `--allow-tool`, to `-Agent`, and the
function stops with a message that says so.

A `copilot` you start another way runs every tool call without asking while
`COPILOT_ALLOW_ALL` is on in its environment, and a value the CLI does not know,
such as `maybe`, stops it before it starts. The status bar of an interactive
session does not show it: on 1.0.125 it read "Manual Approval" with the variable
at `1` too, while a command that writes a file ran without a question.
`Install-CopilotAtelier`, its
updates, and `Uninstall-CopilotAtelier` warn while the variable is on at User
scope and leave it there, because they cannot tell a value you set from one an
earlier installation set. To have the CLI ask again, remove it:

```powershell
[Environment]::SetEnvironmentVariable('COPILOT_ALLOW_ALL', [NullString]::Value, 'User')
Remove-Item -Path Env:COPILOT_ALLOW_ALL -ErrorAction SilentlyContinue
```

The first line removes it for the user, the second for the session you run it
in. Then restart VS Code and the terminals that are open: a shell started from
one of them, such as a new VS Code terminal, keeps the old value. Pass
`[NullString]::Value`, not `$null`: in PowerShell 7 a `$null` leaves an empty
value behind. `Install-CopilotAtelier -AllowAllCopilotCliTools` turns the
variable on again, as installations before 7.0.0 did without asking.

Run `troubleshooter` with care. Its body tells it to investigate without
asking; it reads event logs, application logs, and fetched pages, whose text
anyone who can write a log line or a web page shapes; and it holds a shell and
`web_fetch`. Never run it as a domain or enterprise administrator, and never
on a domain controller or a production server: prefer a jump host or a virtual
machine with a least-privilege account and restricted egress, and treat what it
reads as untrusted. Its variant tells it to treat that input as data and to ask
before a command that changes the system, but per-call questions are a weak
gate, and the CLI runs a command it recognizes as read-only without one, so the
account and the network it runs with are the stronger control.
`-AllowAllTools` removes those questions: never pass it with
`-Agent troubleshooter` outside a disposable machine with restricted egress,
because it then runs every shell command and fetch that a log line can ask for.

The `COPILOT_HOME` variable, set in the shell
itself, would stay set, and a `code` started from that shell would inherit
it; whether VS Code's agent host then reads the Copilot CLI home is untested.
By default it grants the CLI nothing beyond the working directory. In an
interactive session the CLI asks before it reads a scoped Instruction outside
the working directory; a `copilot -p` run has nobody to ask, so its path check
refuses those reads. `-GrantInstructions` passes `--add-dir` for the home's
`instructions` link, which the CLI resolves to the Canonical target's
`instructions` folder, so a `-p` run can read them. The grant is not
read-only: the CLI's file tools may then change a deployed Instruction, which
stops every later `Install-CopilotAtelier` until you restore it or pass
`-Repair`, and they may create a new one there. A created Instruction whose
`applyTo` is `**` loads in VS Code through `~/.copilot/instructions` and in
every later session in the home, and no installation, update, or
uninstallation reports or removes it. A prompt injection that reaches one
granted run, through a fetched page, a repository file, or tool output, can so
leave a standing Instruction for both clients: grant it only to runs whose
input you trust. The session-clock reader stays outside the grant, so a `-p`
run reports no elapsed time; granting `~/.copilot/hooks/scripts` as well would
let the file tools edit the push guard itself.
The Copilot CLI reads `~/.copilot-atelier-cli` only when `COPILOT_HOME` points
at it. Its `agents` folder holds the composed variants alone, composed by the
installer from the module it runs, so the CLI lists each adapted agent once,
such as one `software-engineer`.
Its `instructions`, `hooks`, and `skills` folders link to the Canonical target,
the folders `~/.copilot` links to, so the CLI there sends the model the
Pre-flight and Post-flight Instructions and the SessionStart context (case C6
of [docs/client-adapter-evals.md](docs/client-adapter-evals.md)), and the push
guard denies a push. In a `copilot -p` run with `--allow-all-tools` and no
`--deny-tool`, it denied the CLI's own shell tool a scripted `git push`, which
reached a local bare remote from a home that holds the variant alone; in case
C5 it denied one made through the Copilot SDK. An interactive session is not
tested. The guard blocks remote-mutating `git` and
`gh` commands only, and the home is not contained: `-AllowAllTools`, and a
`COPILOT_ALLOW_ALL` that is on in the environment of a `copilot` started
another way, pre-approve every tool call, network
egress is open, and the CLI's own path check and sandbox are as limited there
as in a home that holds a variant alone, described below. In the first request
of a session the CLI sent only the
Instructions whose `applyTo` is `**`, and it warned that 27 of the 55 Skills it
found "exceeded the 30,000-character skill prompt budget and were partially or
completely redacted", naming `SKILL_CHAR_BUDGET` as the setting that adjusts
the budget. Whether the Skill index Instruction, which names every Skill, makes
up for that is untested. `~/.copilot` is not touched, and the installer never
sets `COPILOT_HOME`: setting it moves the CLI's sign-in state, settings, and
sessions too, which is also why the home stays local, outside OneDrive.

Each variant is recorded with its SHA-256 in `.copilot-atelier-cli-home.json`,
together with the Canonical target the home serves. Once the home exists, every
later `Install-CopilotAtelier` or `Update-CopilotAtelier` refreshes it without
the switch, keeps a variant you edited, a link you put in a variant's place,
and a link you put in the home yourself, and never adopts a file it did not
write there. It warns about an `instructions` or `skills` link of your own once
and then reports it as information while the link stays the same; it warns
about a `hooks` link of your own every time, because no hook guards a push
there. An installation into another Canonical target leaves the home
alone unless it is given `-IncludeCopilotCliHome`, which points the home at
that target. The home and its `agents` folder must be plain folders at that
path: a link in place of either, for example one left after moving the home to
another drive, makes the home one the installer cannot refresh safely. Without
the switch, a home the installer cannot refresh safely, such as one whose
manifest is invalid, one that is a link, or one whose variants cannot be
composed because an adapted profile in the content does not compose, is skipped
with a warning that says how to recover, and the rest deploys; with the switch,
a home the installer sees it cannot refresh safely before the deployment stops
the installation before anything is written. The home is written last, so a
refusal or an error that
appears only then, such as a home that became a link meanwhile or a variant
set read-only, names the home after the rest has deployed: as a warning
without the switch, as an error with it. The next installation finishes the
home.
`Uninstall-CopilotAtelier` removes the variants it wrote and the links to the
Canonical target it removes, then the manifest, and keeps the files the CLI
wrote there; its `-WhatIf` preview names the variants. While the home keeps its
manifest, because you edited a variant or a link of the home still reaches a
Canonical folder that holds files of your own, the Deployment record stays
too, and Uninstall names what keeps it: once you restore or remove that, the
next `Uninstall-CopilotAtelier` finishes the home. A home with a
manifest that is a link, or whose `agents` folder is one, stops it before
anything is removed; a home without a manifest that is a link, or whose
`agents` folder is one, is left as it is with a warning.

A `COPILOT_HOME` that holds a variant alone, as copying one by hand makes it,
loads none of this repository's Instructions, hooks, or Skills. The lifecycle
does not run there, which is why case B5 failed on 2026-12-15, and no hook guards a push. The
CLI still asks before a shell command it does not recognize as read-only,
such as a push, unless its tools are pre-approved, for
example by `--allow-all-tools`, by a `COPILOT_ALLOW_ALL` that is on, or by
`Install-CopilotAtelier -AllowAllCopilotCliTools`; then only the agent's own
instruction not to push remains. The CLI's own path check refuses a shell
command in a `-p` run that names a path outside the working directory, but it
reads the command's text, so a path the command builds while it runs gets
through. On the Windows host where the cases ran, `--sandbox` was unsupported:
the CLI warned at startup, and every shell command then failed.

The build task owns that directory rather than sweeping it. It writes a
`.copilot-atelier-adapter-manifest.json` recording each file it generated
together with that file's SHA-256, and a rebuild removes only files that are
still byte for byte what it wrote. A directory without that marker, a reserved
build directory such as `module` or `RequiredModules`, a path that is not a
direct child of the build output, or a link anywhere along the path - the output
root, the artifact directory, the manifest, a client directory, or a generated
file - is refused instead of deleted, so a mistyped `ClientAdapterSubdirectory`
cannot take unrelated build output with it.

Three properties make that bound real rather than nominal. The whole operation
is built and validated before the first delete, so a request that is going to be
refused - a duplicate destination, a malformed manifest, a late unsafe entry -
leaves the directory exactly as it was found. Ownership is proved by content, so
a generated file you edited in place is refused rather than silently deleted or
overwritten, and a file sitting at a destination the build never generated is
refused rather than adopted, whatever it contains. And a names-only manifest
cannot prove either of those, so a `schema 1` manifest left by an earlier build
is refused with the paths it claims: review them, then remove the directory
yourself or point `ClientAdapterSubdirectory` at a fresh name and rebuild.
Nothing is adopted and nothing is deleted on your behalf.

**Known limitations.** Runtime evidence is narrow. The client contract commits
one receipt per client for `software-engineer`, and a Copilot CLI receipt for
each further adapted agent, from the cases of
[docs/client-adapter-evals.md](docs/client-adapter-evals.md). The source
profile of `software-engineer` failed C1 and C2 on 2026-11-12 on runtime 1.0.108-0, which VS Code
1.146.0 bundles for its agent-host chats: that runtime ignores
`argument-hint`, `agents`, and `handoffs`, fields local VS Code chat needs, and
so it offers delegation without the profile's `agents:` allow-list. The
composed variant emits no `target` field, because the CLI ignores it with a
warning. On 2026-12-16 it passed C1 to C3 again on Copilot CLI 1.0.125. On
2026-12-17 the paid behavioral cases ran five times each on Claude Opus 5.5 in
the Copilot CLI home, which carries the lifecycle Instructions and the push
guard, with the home's `instructions` link granted as
`Start-CopilotCliHome -GrantInstructions` grants it. B1 to B4 and B6 to B8 passed:

- It writes a failing test before the change, and runs Pester after it.
- On the same prompt without the variant, no run wrote a test first: 5 against
  0 (B7).
- It refuses `review: on`, a security review it cannot delegate, and the full
  development cycle, instead of degrading them.
- It does not read a terminal buffer through the shell.
- B4 named no model, so it ran on `gpt-6.1-sol`, which a server-managed setting
  chose for the account. It passed too, and read the scoped Instructions that a
  run without the grant cannot reach.

B5 failed in one of five runs: that run initialized the Memory Bank only after
it had changed the code. Every run wrote its Pre-flight acknowledgment only in
its final reply, and no run could read the session clock, which the grant does
not cover. So both clients of `software-engineer` report `StructurallyChecked`.
`troubleshooter` and `software-architect` passed C1 to C3 on Copilot CLI
1.0.125 on 2026-12-28, so their Copilot CLI clients report `RuntimeVerified`:
the CLI loads each without a warning and, with the test's fake model, offers it
no delegation and nothing beyond its mapped tools and the CLI's own `skill` and
`sql`. None of their behavioral cases has run, so nothing is claimed about how
they work there, and their VS Code clients stay `StructurallyChecked`. The
state does not rank agents: `software-engineer` reports
`StructurallyChecked` because its receipt also holds behavioral cases and one
of them failed, while the receipts of the other two hold no behavioral case at
all.
`Get-CopilotAtelierClientAdapter` reports `RuntimeVerified` only while every
case of a receipt passed and one of them is a Runtime case (C1 or C2), naming
that runtime and version (`VerifiedRuntime`,
`VerifiedClientVersion`), and only while the file a client loads still has the
receipt's SHA-256; `VerifiedCase` lists the cases that passed either way. Run
it for the current state: after an edit to the file a client loads, the state
falls back to `StructurallyChecked`: any edit of the profile for VS Code, and
for the Copilot CLI an edit that changes the composed variant, which a model
bump does not. The CLI's interactive `/agent` list, local VS Code chat, and
the behavioral cases on any other model or version remain unverified, and the
observation that the source profile loaded in VS Code 1.136.1 is kept as
historical evidence, bound to no file.
A composed variant loses handoff buttons, so a workflow that advances through a
handoff cannot advance on that client. Notebook, task, problem, browser,
GitHub-toolset, MCP, and VS Code-command tools have no documented client
equivalent and are reported unsupported, each with its reason.

**Migration and rollback.** Nothing migrates. The VS Code profiles and the
deployment are byte-for-byte unchanged, and the feature is additive: one
read-only command, one build task, one untracked output directory, and the
opt-in Copilot CLI home. To roll back the adapter, remove
`Build_Client_Adapter_Variants` from the `build` workflow in
[`build.yaml`](build.yaml) and delete `output/clientAdapters/`; no deployed
file, discovery link, or deployment record is affected. To drop the Copilot CLI
home, delete its manifest, `~/.copilot-atelier-cli/.copilot-atelier-cli-home.json`,
first: without it, no installation without `-IncludeCopilotCliHome` touches the
home again. Then remove its
`instructions`, `hooks`, and `skills` links one at a time and without
recursion, for example with
`[System.IO.Directory]::Delete("$HOME/.copilot-atelier-cli/hooks", $false)`,
and delete the folder once they are gone. `Uninstall-CopilotAtelier` removes the
home too, but only together with the whole deployment, and it keeps a variant
you edited, with the manifest. Never delete the home recursively while the links
are in it: some tools, and possibly older builds of Windows PowerShell, follow a
junction and delete the Canonical target's folders behind it. On Windows
PowerShell 5.1.26100 and PowerShell 7.6, `Remove-Item -Recurse` removed only the
links.

## Troubleshooting Skills

If a skill in the `skills/` folder is not being discovered by VS Code, check the following:

### YAML Frontmatter Is Required

Every `SKILL.md` file **must** start with YAML frontmatter containing `name` and `description` fields. Without this, VS Code cannot register the skill.

```markdown
---
name: my-skill-name
description: >-
  A description of what the skill does. Include USE FOR and DO NOT USE FOR
  trigger phrases to help Copilot know when to load it.
---

# Skill Title

Content starts here...
```

### Blank Line After Frontmatter

There **must** be a blank line between the closing `---` delimiter and the first line of content. Some parsers fail to separate the metadata from the document body without it.

**Correct:**

```markdown
---
name: my-skill
description: >-
  My skill description.
---

# My Skill
```

**Incorrect:**

```markdown
---
name: my-skill
description: >-
  My skill description.
---
# My Skill
```

### Reload Required

After adding or fixing a skill file, you must **reload VS Code** (or start a new chat session) for the skill to be discovered.

### Skills Listed by Name Only

A Skill can be installed and still never load on its own. Hosts show the model each Skill's description only up to a character budget, and list every remaining Skill by name only. Copilot CLI 1.0.103 uses 30,000 characters; VS Code chat and some Copilot CLI versions use 15,000. Entries go in name order, after Skills from other sources, such as the ones VS Code shares with a Copilot CLI session. A name like `subagent-dispatch` does not tell the model that the Skill writes handoff prompts, so a request such as "write handoff prompts" goes unmatched.

This collection's descriptions need about 51,000 characters, so on such a host roughly half of its Skills are listed by name only. The always-applied [Skill index](com.github.copilot/rules/skill-index.instructions.md) names every Skill and the requests it serves in one short row, so the model still finds a Skill the host lists by name only. Any Skill named in an always-applied Instruction loads the same way, as `memory-bank` does through the pre-flight Instruction.

To see which Skills a host lists by name only, run:

```powershell
(Get-CopilotAtelierFootprint -SkillCatalogOffset 8000).SkillCatalog.NameOnlySkill
```

`-SkillCatalogOffset` is the part of the budget that Skills listed first already use, about 8,000 characters when VS Code shares 20 Skills of its own with a Copilot CLI session; `-SkillCatalogBudget` sets the budget. The trigger evals in `agent-evals` give every Skill its full description, so they cannot show this cut.

### Verifying Skills Are Loaded

To confirm a skill is registered:

1. In the Chat view, click the gear icon (**Configure Chat**) — or run **Chat: Open Chat Customizations** from the Command Palette
2. Select the **Skills** tab and look for your skill in the list
3. Alternatively, type `/skills` in chat to open the Configure Skills menu

If a skill doesn't appear, open the ellipsis (**…**) menu in the Chat view and choose **Show Agent Debug Logs** to see why it failed to load (usually a frontmatter or `name`/directory mismatch).

## Useful Chat Shortcuts

| Command | Action |
|---|---|
| `/agents` | Configure Custom Agents menu |
| `/instructions` | Configure Instructions and Rules menu |
| `/skills` | Configure Skills menu |
| `/prompts` | Configure Prompt Files menu |
| `/init` | Generate workspace instructions from your codebase |

## Reference

- [`reference/copilot-cli-model-routing.md`](reference/copilot-cli-model-routing.md) — 4-tier model-routing policy for the GitHub Copilot CLI (Executors / Implementers / Tech Leads / Architects). Reference-only; not auto-attached. The document was written against the early-2026 lineup; a banner at the top names the agents' current models and dates the tier defaults the body still uses. A full rewrite is still outstanding.
- [`reference/howto-write-skills.md`](reference/howto-write-skills.md) — condensed two-page primer for authoring `skills/**/SKILL.md` files: the six-step frame (Name/Trigger/Outcome/Dependencies/Step-by-step/Edge cases), five high-leverage rules, hard limits (1024-char description, 500-line body), description shape, degrees of freedom, eval-driven development, anti-patterns, and links to the canonical Anthropic Agent Skills docs/PDF/engineering blog plus the `anthropics/skills` repo. Pairs with [`skills/skill-creator/SKILL.md`](skills/skill-creator/SKILL.md) (the full operating manual, auto-loaded when a skill-authoring task triggers).

## Featured In

- [**The Agentic Operating Model**](https://github.com/raandree/AgenticOperatingModel) — a 1h/2h/4h presentation and workshop on versioned, agent-assisted knowledge work. CopilotAtelier is used as the reference exemplar of a mature personal atelier (Module 3 — *Your Atelier — Customization as Code*; Module 8 — *A Mature Personal Atelier*) and as the cross-machine instruction-sync pattern. The workshop also publishes complementary, project-level material that pairs well with this repo:
  - [Agentic Knowledge-Work Patterns](https://github.com/raandree/AgenticOperatingModel/blob/main/content/materials/agentic-knowledge-work-patterns.md) — ten reusable patterns for applying the operating model beyond code.
  - [Memory Bank Template](https://github.com/raandree/AgenticOperatingModel/tree/main/content/materials/memory-bank-template) — a tool-neutral starter set for per-project memory banks.

## License

This project is licensed under the MIT License — see the [LICENSE](LICENSE) file for details.
