---
status: current
last-verified: 2026-11-12
owner: software-engineer
source: build.yaml and source/
---

# Tech context

## Technology stack

| Layer | Technology | Purpose |
|---|---|---|
| IDE | VS Code | Primary development environment |
| AI assistant | GitHub Copilot with Claude Opus 5.5, Sonnet 5.5 fallback | Code, review, and documentation |
| Sync | OneDrive | Cross-machine Customization distribution |
| Distribution | PowerShell Gallery module `CopilotAtelier` | Versioned install and update |
| Build | Sampler, ModuleBuilder, InvokeBuild | Module build, package, and release |
| Versioning | GitVersion via `GitVersion.yml` | Semantic version from git history |
| CI/CD | GitHub Actions (`.github/workflows/ci.yml`) | Build, cross-platform test, publish |
| Setup | PowerShell 5.1+ | Client configuration and file deployment |
| Version control | Git | Repository history and collaboration |
| Tests | Pester 5 | Setup, module, and Customization regression checks |
| Skill conformance | `uv` fetching upstream `skills-ref` (pinned) | Validates `Skills/*` against the open specification |
| Optional plan review | Node 22.12+ with `markdown-it`, DOMPurify, `jsdom`, Mermaid 12, Lucide, Playwright | `tools/plan-review` only; never installed for module consumers |

`uv` is the module's only non-PowerShell dependency and is test-only: without it
the conformance gate skips locally and throws in CI, which installs it.
`tools/plan-review` is opt-in: its `npm install` is run by hand, its dependency-free half runs in the gate through `tests/PlanReview.Tests.ps1`,
CI's `Plan Review Package` job runs `npm ci --ignore-scripts`, `npm test`, and `npm audit --omit=dev` on Ubuntu with Node 26, so any new runtime advisory fails every pull request,
and its Playwright checks drive installed Microsoft Edge (`msedge` channel), on a developer machine only. `jsdom` stays on 28 for the Node 22.12 floor; never run `npm audit fix --force`.

## Module layout

`source/` holds the manifest, the empty root module that ModuleBuilder fills, the
public commands, and private deployment, path, link, JSONC, keybinding, and version
helpers; a version string with its prerelease label is never cast to `[System.Version]`. `.build/Copy_Customizations_To_Output.build.ps1` copies the root
Customization directories listed in `build.yaml` into the built module at
`output/module/CopilotAtelier/<version>/`.

> Sampler 0.120.0 ships a `WorkspaceDependencies` task whose
> `BuiltModuleSubdirectory` property default is `module`, and InvokeBuild treats
> an empty string as an unset property. That default therefore wins over
> `build.yaml`, so `BuiltModuleSubdirectory` must stay `module` or the built
> module manifest is looked up in the wrong place. Tests match the subdirectory
> rather than hard-coding it.

| Command | Purpose |
|---|---|
| `Install-CopilotAtelier` | Deploy the Customizations, link `~/.copilot`, merge settings and keybindings, write the Deployment record |
| `Update-CopilotAtelier` | Compare against the Gallery (stable; previews with `-AllowPrerelease`), install a newer version, redeploy |
| `Get-CopilotAtelierVersion` | Report installed version and preview label, deployed version, and currency |
| `Get-CopilotAtelierProfile` | Read-only report of each installation profile and the Skills it deploys |
| `Get-CopilotAtelierFootprint` | Read-only footprint report of the Customization collection with loading-reduction opportunities and the Skills a host lists by name only (`SkillCatalog`) |
| `Get-CopilotAtelierClientAdapter` | Read-only report of how a Custom agent profile is composed per Copilot client, what that client cannot do, and how far its runtime receipt reaches |
| `Test-CopilotAtelier` | Read-only deployment, hash, link, hook, and settings diagnostics |
| `Uninstall-CopilotAtelier` | Remove unchanged owned files; preserve personal content and configuration |

`Build_Client_Adapter_Variants` composes the client-specific Custom agent
variants into `output/clientAdapters/<client>/` — outside the built module,
`CustomizationDirectory`, and the tracked tree the plugin channel publishes. It
owns that directory through a schema 2 `.copilot-atelier-adapter-manifest.json`
recording a SHA-256 per generated file: every path component is guarded, the
whole operation is validated before the first delete, and only files still byte
for byte what it wrote are removed.

## Deployment boundary

`Install-CopilotAtelier` deploys only these directories to the Canonical
target:

- `agents/`
- `instructions/`
- `skills/`
- `prompts/`
- `hooks/`

The repository-local `.memory-bank/`, `tests/`, `Reference/`, the build system,
`plugin.json`, and documentation are not copied. `Keybindings/keybindings.json`
is merged into the VS Code user profile. `.copilotatelier.json` records the
version and schema-1 Owned-file paths with SHA-256. During apply it also records
pending operations and verified staging state; completed records remain schema
1. Matching untracked files remain unowned; legacy records cannot authorize
removal. Explicit Repair affects recorded files only. Install and Update accept
TargetPath and reject ambiguous account selection without prompting. Local
install/removal callers on one target coordinate with an exclusive handle.

Only `skills/` is selectable. `-InstallationProfile`, `-IncludeSkill`, and
`-ExcludeSkill` narrow it to whole Skill folders; the other four directories
always deploy in full. The resolved selection is an additive optional
`Selection` field in schema 1, omitted for a complete installation, so older and
default records are unchanged. The native Agent Plugins channel has no selection
mechanism.

## Discovery model

The Canonical target is `CopilotAtelier/` under a detected OneDrive root or the
user profile, unless TargetPath selects it explicitly. Windows requires an
existing root from `OneDriveConsumer` or `OneDriveCommercial`, not the generic
variable or a folder alone. macOS/Linux discovery is unchanged. Discovery links
expose `~/.copilot/{agents,instructions,skills,prompts,hooks}`.

- Windows uses NTFS junctions.
- macOS and Linux use symbolic links.
- Agents, Instructions, and Skills need no `chat.*FilesLocations` entry.
- Prompts additionally use `chat.promptFilesLocations = ~/.copilot/prompts`.
- Hooks additionally use `chat.hookFilesLocations = ~/.copilot/hooks`.
- `-IncludeClaudeCodeLinks` adds `~/.claude/skills` and `~/.agents/skills`. It
  is off by default because VS Code reads all three user-level skill locations
  and would register every Skill more than once.
- Setup removes historical `~/CopilotAtelier/*` and
  `~/OneDrive/CopilotAtelier/*` entries while preserving unrelated user paths.

## VS Code settings

| Setting | Value | Purpose |
|---|---|---|
| `chat.includeApplyingInstructions` | `true` | Apply Instructions by `applyTo` |
| `chat.includeReferencedInstructions` | `true` | Resolve referenced Instruction content |
| `chat.hookFilesLocations` | `~/.copilot/hooks` | Load the shared lifecycle hooks |
| `github.copilot.chat.agent.thinkingTool` | `true` | Enable reasoning tools |
| `github.copilot.chat.search.semanticTextResults` | `true` | Improve semantic search |
| `github.copilot.chat.skillTool.enabled` | `true` | Allow `context: fork` Skills |
| `github.copilot.chat.agent.maxRequests` | `500` | Support long agent workflows |
| `gitlens.ai.vscode.model` | `copilot:claude-opus-5.5` | GitLens model |

Custom agents declare `model` as a priority array. The last entry must be a GA model so a retirement degrades instead of breaking every agent,
and every entry must be one the Copilot offers: the Copilot SDK host does not start an agent none of whose models is offered (Decision record 0029).

## Execution constraints

Use the shared execution-safety Instruction. A detached `*>&1 | Out-File` run
loses a terminating error to standard error, so wrap an entry point such as
`Setup-CopilotSettings.ps1` in `try`/`catch` that logs the error record.

## Validation

- `./build.ps1 -Tasks build, test` is the full gate. Add `-ResolveDependency`
  on the first run.
- Test CI-affecting changes in a temporary clean clone with copied `output/`
  artifacts and `./build.ps1 -Tasks test`; local ignored files can mask failures.
- Read non-ASCII Markdown with `-Encoding UTF8` on Windows PowerShell 5.1;
  its ANSI default corrupts BOM-less UTF-8.
- Environment-bound tests use `BeforeDiscovery` probes and `-Skip`, never
  discovery-failing `#requires`. Reserve `Unit` for portable tests: Linux selects
  by tag. Hooks resolve payload paths with .NET to avoid provider errors
  contaminating their JSON output through merged streams.
- Workflow step `shell` forbids expressions; matrix shells belong in
  `jobs.<job_id>.defaults.run`, enforced by `tests/Workflows.Tests.ps1`.
- `tests/` owns suite coverage: 50% average routing context reduction without
  `general`-only cases, Memory Bank line budgets, shrink-only Skill body bounds.
- PowerShell changes require AST, focused Pester, and available PSScriptAnalyzer;
  Markdown Customizations need frontmatter checks and clean lint diagnostics.
- Pester 5.7.1 result serialization stores file/provider references as paths or
  labels to avoid `Export-Clixml` stalls. `Initialize_TestResultSerialization`
  restores caller type data through build-exit cleanup, including failures.
- The hook harness's SDK sessions pass `enableConfigDiscovery`, `enableFileHooks`,
  and `enableSkills`; without them SDK 1.0.30-preview.0 loads no user hooks. `tests/ClientAdapterRuntime.Tests.ps1` reuses that fixture to list and select agents. VS Code 1.150.0 bundles SDK 2.0 (`@microsoft/copilot-sdk-win32-x64`, runtime 1.0.122, protocol 4): it needs a client `mode`, `RuntimeConnection.forSpawnedStdio`, and `inference.providers` in place of `provider`, and cannot drive a Copilot CLI that speaks protocol 3, such as 1.0.96; `ai/sdk2-runtime-fixtures` ports the fixtures and keeps SDK 1.x on its proven options.

## Releases

- The release run's `Create_ChangeLog_GitHub_PR` pushes `updateChangelogAfterv<version>`
  before it opens the pull request, so after a failed pull request step (only
  logged) open it from that branch; the rollover drops `CHANGELOG.md`'s final
  newline (MD047), so restore it in a commit on the branch before merging.

## Sources of truth

Avoid duplicate inventories: `com.github.copilot/{agents,rules,commands,hooks}`
owns Custom agents, Instructions, Prompts, and lifecycle events; `skills/` owns
Skill descriptions. The source manifest owns exports, `build.yaml` owns build,
test, and payload configuration, and `plugin.json` owns the plugin manifest.
Use `README.md` for the catalog and `CHANGELOG.md` plus git for history.

## Development setup

Clone, then run `Setup-CopilotSettings.ps1` to deploy or
`./build.ps1 -ResolveDependency -Tasks build, test` to validate. Restart VS Code
or reselect the Custom agent, then check Copilot Chat discovery diagnostics.
