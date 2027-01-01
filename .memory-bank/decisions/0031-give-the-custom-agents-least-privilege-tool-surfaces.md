---
status: accepted
date: 2026-12-31
last-verified: 2026-12-31
owner: software-architect
source: brief 22 (22-least-privilege-agents.prompt.md); owner rulings of 2026-12-30 and 2026-12-31; the Security Reviewer's threat model of 2026-12-31 (local handoff report); front-matter parse of e94bb58; VS Code documentation of 2026-12-15; the tool inventories of VS Code 1.151.1 Copilot-harness chats on Prox1
---

# Design Concept: least-privilege tool surfaces for the Custom agents

> Status: ACCEPTED. The owner signed it off on 2026-12-31 after a revision from the Security Reviewer's threat model (local handoff report `reports/22-least-privilege-agents.threat-model.md`). The threat model had advised against signing off the first version and kept every planned removal. The owner decided its five questions (*Rulings*), and brief 23 implements this record.
> Interview conducted: 2026-12-30 08:22 UTC to 2026-12-31 13:42 UTC, at the depth of a named subset: purpose, clients, keeps, security, failure modes, edge cases, rollback, and non-goals.
> Override log: none. The owner changed one premise mid-interview: every working agent researches in an interactive browser, runs code and Pester, and builds the repository it works in. That premise replaced the role-narrow option, and three earlier choices were asked again under it.

## Purpose

Twelve of the seventeen Custom agents carry nearly the same copied tool list of 49 to 66 tools. Each one can read private data, take in untrusted content, and send data out, and only its prose says it should not. This record gives every agent in scope the tools its role uses and nothing more. It records honestly where a role needs all three legs of the lethal trifecta and names what can contain that. It closes `software-engineer-contoso`'s subagent path; its handoffs stay, by the owner's choice. And it makes the tests check each agent against its surface instead of demanding a common baseline. It does not contain the open agents: the owner accepts RES-1 and RES-2 as Critical.

Success is measured by the quantified requirements below. Failure means an agent the owner uses loses a workflow in the Copilot harness or the Copilot CLI, or a test still passes when an agent regains a removed tool.

## Decision outcome

Chosen: option B of *Design options and recommendation*, each agent's tool list today minus the removals.

- The 13 agents in scope hold exactly the tools of *Per-agent surfaces*, 591 instead of 693.
- Every agent loses the deny list: the three tools that read other chats, `useMcp`, and seven tools that only work in the Local harness. `career-coach`, `training-writer`, `software-architect`, and `software-engineer-contoso` also lose `agent`.
- Every working agent keeps web fetch, the integrated browser, the terminal, and its test tools, and no agent gains a tool.
- The tests check each agent against its surface, and a trifecta test names every agent that holds a channel, with its reason.
- The owner accepts RES-1 and RES-2 as Critical; *Security* names what would close them.

## Scope

In scope (owner, 2026-12-30): the twelve open agents (`career-coach`, `devops-training-writer`, `legal-researcher`, `qc-inspector`, `research-analyst`, `security-reviewer`, `software-architect`, `software-engineer`, `tax-researcher`, `technical-writer`, `training-writer`, `troubleshooter`) and `software-engineer-contoso`. Also in scope: their tests, the agents README, the three Copilot CLI variants these changes alter, and the records of this change.

## Non-goals

- The four other contained agents (`quarantined-reader`, `spec-completion-controller`, `spec-completion-reviewer`, `spec-work-implementer`) keep their tool lists. The new trifecta test only names `spec-completion-controller` as an exception.
- No new Custom agent: a contained reviewer for Contoso goes to the backlog.
- No delegation hook and no removal of `agent` from the six agents that keep it (owner, after the threat model). No change to `disable-model-invocation` (TM-10).
- No change to the owner's machine or GitHub settings: the controls of the two machine-local findings (TM-02, TM-03) are in the local report, and the one repository change they need gets its own brief.
- No change to how `Test-CopilotAtelier` rates a modified agent file (backlog, RES-7).
- No migration of Prompt files to Skills. The Copilot harness does not load `*.prompt.md`; that migration goes to the backlog.
- No prompt-budget refactor of the four oversized agents. Bodies may only shrink here.
- No environment containment on Prox1. The sandbox needs Windows 11; the record names the controls but builds none.
- No paid run: B1 to B8 run again only on the owner's separate yes and cap.
- No addition of a tool to any agent (owner: no agent gains a tool).

## Stakeholders

| Who | Stake |
|---|---|
| Owner (`raandree`) | Uses 11 of the 13 agents in VS Code's Copilot harness, and `software-engineer`, `troubleshooter`, and `software-architect` in the Copilot CLI too; does not use the Local harness; does not use `qc-inspector` or Contoso, but asked to decide every removal for them too |
| Module and plugin consumers | Get the new lists on the next preview, including Local-harness users until VS Code removes Local in February 2027 |
| Software Engineer Custom agent | Implements this record in brief 23, in a new chat (owner, 2026-12-31) |
| Security Reviewer Custom agent | Threat-modeled this record on 2026-12-31 (local report), and reviews the finished diff (`review: on`) |
| CI | Runs the changed suites on three systems |

## Inputs

- Brief 22 and its evidence, re-checked on `e94bb58` (see *Evidence corrections*).
- The front matter of all 17 agent files, parsed with `powershell-yaml` on 2026-12-30.
- `tests/AgentRuntimeToolNames.Tests.ps1`, `tests/CustomizationSecurity.Tests.ps1`, `tests/SharedLifecycle.Tests.ps1`, `tests/SoftwareEngineerAgent.Tests.ps1`, `tests/SoftwareArchitectAgent.Tests.ps1`, `tests/AgentInheritance.Tests.ps1`, and `tests/AgentBestPractices.Tests.ps1`.
- `source/Private/Get-CopilotAtelierClientContract.ps1` and `ConvertTo-CopilotAtelierClientAgent.ps1`.
- The VS Code documentation of 2026-12-15: the custom agent file reference, the hooks reference, agent sandboxing, browser tools, agent harnesses, and the move to the Copilot harness.
- This chat: a VS Code 1.151.1 Copilot-harness chat with `software-architect` selected. Its tool inventory and delegation targets were read on 2026-12-30.
- The Security Reviewer's threat model of 2026-12-31 (local report): a read-only listing of `general-purpose`'s tools, the tool inventory of a chat with `security-reviewer` selected, and 13 offline push-guard payloads.
- The owner's rulings of 2026-12-30 and 2026-12-31 (see *Rulings*).

## Outputs

- 13 agent files: front matter; Contoso's body and its `description`; the MCP paragraphs of `security-reviewer` and `technical-writer`.
- `com.github.copilot/agents/README.md`, including a note that the surfaces bind only while the deployed agent files are intact.
- `com.github.copilot/rules/copilot-authoring.instructions.md` (TM-09).
- The test files named under *Tests*.
- The receipts of the three CLI variants in the client contract.
- `CHANGELOG.md`.
- This record, accepted on sign-off; a partial-supersession note in Decision record 0026.
- The Memory Bank: the Critical finding in `activeContext.md`, plus `progress.md`.
- Backlog items in the handoff folder.

## Evidence corrections

Every count, delegation list, and test pin in the brief holds on `e94bb58`. These additions and differences were found:

1. Beyond the brief's baseline, six open agents hold `github` (`research-analyst`, `security-reviewer`, `software-architect`, `software-engineer`, `technical-writer`, `troubleshooter`), and five hold `codeInterpreter` (the same six without `software-architect`). Three hold `vscode/installExtension` (`security-reviewer`, `software-engineer`, `troubleshooter`). Contoso holds `vscode/runCommand` and `vscode/vscodeAPI`, which the network classifier treats as local.
2. The VS Code reference of 2026-12-15 calls the `agents:` coordinator controls "Local-only". It also says VS Code removes the Local harness in February 2027, and that the Copilot harness does not load `*.prompt.md` files.
3. In this Copilot-harness chat the delegation tool offers VS Code's built-in `general-purpose` agent (all tools; item 13 lists them), the built-in `explore`, `research`, `rubber-duck`, `code-review`, and `security-review`, and every custom agent without `disable-model-invocation: true`. That holds although `software-architect` lists only two agents. Agents with `disable-model-invocation: true` were absent. So in the Copilot harness `devops-training-writer` cannot run `training-writer`, `research-analyst` cannot run `legal-researcher` or `tax-researcher`, and `troubleshooter` cannot run `software-engineer` as a subagent. That gap predates this record.
4. In the same chat, `github`, `web/githubRepo`, `web/githubTextSearch`, `vscode/extensions`, and `useMcp` enabled no tool, although the VS Code user `mcp.json` configures five servers (Firecrawl, GitHub, Playwright, MarkItDown, draw.io). A tool search found none of their tools.
5. The push guard `Block-RemoteMutation.ps1` reads only the fields that carry command text. A GitHub MCP write tool has no such field, so in the Local harness `github` was a remote-mutation path the guard never read.
6. Agent-scoped `hooks` exist in both harnesses. They run only in trusted folders, a `preToolUse` timeout falls through to normal permissions, and GitHub resolves their paths from the repository root.
7. VS Code's Copilot harness has OS-level agent sandboxing for terminal commands and their child processes. It works per session, not per agent, and blocks network only when configured. On Windows it is experimental and needs Windows 11 25H2, build 26200.9550 or later, or 26H1, build 28000.3086 or later. Prox1 runs Windows Server 2025, build 26100.34034, so it is unavailable here.
8. The composer prints both the emitted tools and the count of unsupported source tools into every CLI variant. So removing any tool from an adapted agent changes that variant's hash. This is a prediction from the code; *Copilot CLI variants* gives the details.
9. The VS Code runtime receipt binds the source `software-engineer.agent.md` (`8bb72f5d…`, unchanged today), so editing that file invalidates it. Its C1 and C2 failed, so the VS Code claim is `StructurallyChecked` either way. `software-engineer`'s CLI receipt also withholds the claim today, because B5 failed (4 of 5).
10. The Post-flight lifecycle needs a terminal and editing on every Substantive turn (commit, checks, session clock), and `SoftwareArchitectAgent.Tests.ps1` pins that reason. No agent that closes turns can lose its terminal.
11. The ELSTER Skill drives the integrated browser's Playwright tool on a page the user shares. `social-signal-sweep` falls back to the browser; `authenticated-web-extraction` uses Playwright in the terminal.
12. Minor, outside this record: the prompt-budget baseline holds `career-coach` at 35,728 characters, while the Memory Bank says 35,672.

The threat model of 2026-12-31 added these (local report):

13. A `general-purpose` subagent, started from `security-reviewer`, listed its own tools without calling any (TM-01):
    - Loaded: `powershell`, `edit`, `create`, `web_fetch`, `web_search`, `task`, `session_store_sql`, and `enable_computer_use`.
    - Deferred and loadable through tool search:
      - GitHub MCP write tools: `push_files`, `create_or_update_file`, `delete_file`, `create_branch`, `merge_pull_request`, `create_repository`, `delete_repository`, `fork_repository`, and `issue_write`.
      - GitKraken's `git_push`, `git_commit`, `pull_request_create`, and `issues_create`.
      - Playwright MCP, including `browser_run_code_unsafe` and `browser_file_upload`.
      - About 70 Azure MCP tools, and Pylance's `pylanceRunCodeSnippet`.
      - The VS Code tools `list_sessions`, `get_session_context`, `set_workspace`, `send_message`, `create_session`, `delete_session`, `run_artifact_action`, `set_artifact_automation`, `configureAutomation`, `runAutomation`, `extensions_manage`, `installPythonPackage`, and `runNotebookCell`.
    - The installed extensions and the configured MCP servers corroborate each family.
    - The delegation list also offers 15 agents that two Azure extensions contribute, each with terminal, web, and wildcard MCP tools, and 18 `vscode-agent-<sha1>` aliases of forwarded agent files.
14. In the Security Reviewer's chat, none of `codeInterpreter`, `vscode/installExtension`, `vscode/runCommand`, `vscode/extensions`, `vscode/vscodeAPI`, `vscode/newWorkspace`, `github`, `web/githubRepo`, `web/githubTextSearch`, and `useMcp` resolved to a tool. `runTask`, `createAndRunTask`, `runTests`, `testFailure`, `problems`, and `usages` were live there, and `getNotebookSummary` was live for the architect. The three cross-chat tools are live today, so removing them is a real reduction for direct use.
15. The shipped push guard (SHA-256 `e94968a0…57a3`) was run offline on 13 payloads.
    - It blocks a push in `createAndRunTask`'s inline task, whether written in `task.command` alone or split over `task.command` and `task.args`.
    - It allows `runTask` by ID, `runNotebookCell` by cell ID, and `runTests`.
    - It allows a push that a file tool writes into `.vscode/tasks.json` or into a notebook cell, and a GitHub MCP `push_files`.
    - It also allows a script run by its path from the terminal.
    - Whether the agent host runs the guard for VS Code client tools at all is not measured (TBD-8).
16. `request_agent_handoff` accepts any user-invocable custom agent, or `agent` for the default agent. After one confirmation it sends the model-written prompt as the next user message. VS Code adds it to the restricted tool list of every agent that declares front-matter handoffs.
17. `~/.copilot/agents` resolves to a folder the account can write. `Test-CopilotAtelier` reports a modified hook file as an error, but any other modified file, an agent file included, only as a warning (`ModifiedFile`).

## Quantified requirements

| Id | Requirement | Scale | Meter | Past | Must |
|---|---|---|---|---|---|
| QR1 | Surface conformance | In-scope agents whose `tools:` differ from *Per-agent surfaces* | Per-agent map in `SharedLifecycle.Tests.ps1` (count and hash) plus the surface test | n/a | 0 of 13 |
| QR2 | Removed tools stay removed | Occurrences of the 11 removed tool IDs in all 17 agent files | New deny-list test | 98 | 0 |
| QR3 | MCP debt (declarations; reach through delegation is QR9) | Entries in `unrestrictedMcpBaseline` | `CustomizationSecurity.Tests.ps1` | 12 | 0 |
| QR4 | Delegation holders | Agents holding `agent` | Front-matter parse | 11 | 7 (6 in scope, plus `spec-completion-controller`) |
| QR5 | Unnamed trifecta | Agents in a trifecta class (declared channels, or a terminal only) that the matching list does not name | New trifecta test | n/a | 0; lists of 13 and 2 names, both shrink-only |
| QR6 | Lost workflows in the owner's clients | Runtime tools that disappear in the agent host or the CLI beyond the decided removals | Free offline probe (Decision 0026 method) and C2 | n/a | 0 |
| QR7 | Variant verification | Adapted variants without a passing C1 to C3 on their current hash | `ClientAdapterRuntime.Tests.ps1` | n/a | 0 at merge |
| QR8 | Declared tools (observed, not a target) | Tool IDs across the 13 agents | Front-matter parse | 693 | 591 planned (−102, −14.7 %) |
| QR9 | Reach through delegation (observed, accepted) | In-scope agents that can start built-in `general-purpose` | The delegation list of a Copilot-harness chat | 10 | 6 (RES-2, accepted) |

## Design options and recommendation

| Option | What | QR effect | Verdict |
|---|---|---|---|
| A. Role-narrow surfaces | Research and writing agents lose interactive browsing; some lose the browser entirely | Meets QR1–QR5 but fails QR6: the owner's browser research, ELSTER capture, and consent dialogs break | Rejected by the owner |
| B. Today's list minus removals (chosen) | Every agent keeps the role capabilities it holds: web fetch, the integrated browser, the terminal, and its test tools. Removed: cross-chat tools, MCP, Local-only tools, and delegation where unused | Meets QR1–QR7; QR5 by naming 13 exceptions honestly | Recommended and chosen |
| C. One uniform list for 11 agents | As B, but some agents gain the test runner, notebooks, and scaffolding | Adds execution paths beside the terminal that the push guard is not built to read | Rejected |
| D. Delegation hook | An agent-scoped `preToolUse` hook enforces each `agents:` list | Bounds delegation, but needs a new hook and live checks in both hosts, and fails open on a timeout | Offered twice, before and after the threat model; declined |
| D2. Remove `agent` from all ten | No agent in scope can start a subagent | The only bound that holds in every harness (TM-01); costs the subagents, so `review: on` becomes a handoff | Recommended after the threat model; declined: the owner accepts RES-2 as Critical |
| E. Environment containment | Sandbox, container, or a dedicated account per agent | The only control that breaks the trifecta for the open agents; unavailable on Prox1 | Named, not built |

B wins because it is the only option that keeps every workflow the owner uses (QR6) while closing the paths that serve no role: other chats, MCP, the unguarded GitHub write path, and arbitrary VS Code commands. C loses to B because its extra tools are execution paths the push guard is not built to read. The threat model showed that B bounds direct calls only: for the six agents that keep `agent`, `general-purpose` still offers every removed tool. The owner chose B with that residual accepted (RES-2), rather than D or D2.

## Tool groups

Exact tool IDs under both naming schemes (Decision 0026). A runtime name follows its VS Code name; names the runtime resolves directly need none.

| Group | Tool IDs | Count |
|---|---|---|
| `core` | `search`, `search/changes`, `search/codebase`, `search/fileSearch`, `search/listDirectory`, `search/textSearch`, `search/searchResults`, `search/usages`, runtime `grep`, `glob`; `read/readFile`, `read/problems`, `read/viewImage`; `edit/editFiles`, `edit/createFile`, `edit/createDirectory`; `vscode/askQuestions`, runtime `ask_user`; `todo`; `thinking` | 20 |
| `terminal` | `execute/runInTerminal`, `execute/getTerminalOutput`, `read/terminalLastCommand`, `read/terminalSelection` | 4 |
| `task` | `execute/createAndRunTask` | 1 |
| `workspace` | `vscode/newWorkspace` | 1 |
| `web` | `web/fetch`, runtime `web_fetch` | 2 |
| `browser` | `browser` (deprecated set, kept for Local until February 2027), `vscodeBrowser/openBrowserPage`, `vscodeBrowser/readPage`, `vscodeBrowser/screenshotPage`, `vscodeBrowser/navigatePage`, `vscodeBrowser/clickElement`, `vscodeBrowser/typeInPage`, `vscodeBrowser/hoverElement`, `vscodeBrowser/dragElement`, `vscodeBrowser/handleDialog`, `vscodeBrowser/runPlaywrightCode` | 11 |
| `chat` | `get_current_session`, `add_artifact_or_reference`, `list_artifacts_and_references`, `remove_artifact_or_reference` (current chat only) | 4 |
| `engineering-extras` | `search/findTestFiles`, `read/testFailure`, `runTests`, `execute/runTask`, `edit/rename`, `edit/editNotebook`, `execute/runNotebookCell`, `read/getNotebookSummary`, `read/readNotebookCellOutput`, `vscode/vscodeAPI`, `vscode/getProjectSetupInfo` | 11 |
| `delegation` | `agent`, with an `agents:` list that documents intent; only the Local harness enforces that list. In the Copilot harness it reaches built-in `general-purpose` (evidence 13, RES-2) | 1 |

Removed from every agent, absolutely (the deny list): `list_sessions`, `get_session_context`, `set_workspace`, `useMcp`, `github`, `web/githubRepo`, `web/githubTextSearch`, `codeInterpreter`, `vscode/extensions`, `vscode/installExtension`, `vscode/runCommand`. Still never declared: `create_session`, `send_message`, `rename_chat`, `delete_session`.

## Surfaces

| Surface | Groups | Count without `agent` |
|---|---|---|
| `workbench` | `core`, `terminal`, `task`, `workspace`, `web`, `browser`, `chat` | 43 |
| `engineering` | `workbench` plus all of `engineering-extras` | 54 |
| `design` | `core`, `terminal`, `web`, `browser`, `chat`, plus `search/findTestFiles` and `read/getNotebookSummary`; never `runTests`, `execute/runTask`, `execute/createAndRunTask`, `execute/runNotebookCell`, `codeInterpreter`, or `agent` | 43 |
| `contained-engineering` | `core`, `terminal`, `task`, `workspace`, all of `engineering-extras`; never `web`, `browser`, `chat`, `agent`, or any network tool | 37 |

A `workbench` agent may add, as extras, only `engineering-extras` tools it holds today. No agent gains a tool.

## Per-agent surfaces

| Agent | Surface | Extras | `agents:` | Tools | Removed |
|---|---|---|---|---|---|
| `career-coach` | `workbench` | none | `[]` (was `technical-writer`, `legal-researcher`) | 50 → 43 | `agent`, `web/githubRepo`, `vscode/extensions`, `useMcp`, `set_workspace`, `list_sessions`, `get_session_context` |
| `devops-training-writer` | `workbench` | `agent` | `training-writer`, `technical-writer` | 50 → 44 | `web/githubRepo`, `vscode/extensions`, `useMcp`, `set_workspace`, `list_sessions`, `get_session_context` |
| `legal-researcher` | `workbench` | none | `[]` | 49 → 43 | the six of `devops-training-writer` |
| `qc-inspector` | `workbench` | none | `[]` | 49 → 43 | the same six |
| `research-analyst` | `workbench` | `search/findTestFiles`, `read/testFailure`, `runTests`, `execute/runTask`, `vscode/vscodeAPI`, `agent` | `technical-writer`, `legal-researcher`, `tax-researcher` | 59 → 49 | `web/githubRepo`, `web/githubTextSearch`, `vscode/extensions`, `vscode/runCommand`, `github`, `useMcp`, `codeInterpreter`, `set_workspace`, `list_sessions`, `get_session_context` |
| `security-reviewer` | `workbench` | the five of `research-analyst`, `agent` | `research-analyst` | 60 → 49 | the ten of `research-analyst`, `vscode/installExtension` |
| `software-architect` | `design` | none | `[]` (was `research-analyst`, `security-reviewer`) | 52 → 43 | `agent`, `web/githubRepo`, `web/githubTextSearch`, `vscode/extensions`, `github`, `useMcp`, `set_workspace`, `list_sessions`, `get_session_context` |
| `software-engineer` | `engineering` | `agent` | `security-reviewer`, `technical-writer` | 66 → 55 | all eleven of the deny list |
| `software-engineer-contoso` | `contained-engineering` | none | `[]` (was `security-reviewer`) | 39 → 37 | `agent`, `vscode/runCommand` |
| `tax-researcher` | `workbench` | none | `[]` | 49 → 43 | the six of `devops-training-writer` |
| `technical-writer` | `workbench` | `search/findTestFiles`, `read/testFailure`, `runTests`, `vscode/vscodeAPI`, `agent` | `research-analyst` | 58 → 48 | the ten of `research-analyst` |
| `training-writer` | `workbench` | none | `[]` (was `technical-writer`) | 50 → 43 | `agent` and the six of `devops-training-writer` |
| `troubleshooter` | `workbench` | `search/findTestFiles`, `read/testFailure`, `runTests`, `execute/runTask`, `vscode/vscodeAPI`, `vscode/getProjectSetupInfo`, `edit/rename`, `agent` | `software-engineer`, `technical-writer` | 62 → 51 | all eleven of the deny list |

Handoffs stay as they are for every agent, Contoso's included (owner; re-confirmed after the threat model, RES-4).

## Lethal-trifecta classification

The legs follow the brief, with the terminal counted as the threat model requires (TM-05):

- **Private data:** any workspace read tool. Through a terminal, private data is the whole account the agents run under, not just the workspace.
- **Untrusted content:** `web`, `browser`, MCP, or GitHub tools, and anything a terminal fetches.
- **Outbound channel:** a terminal, `web_fetch`, browser navigation, MCP, or GitHub tools.

So a terminal alone holds all three legs. `agent` counts as all three as well, because in the Copilot harness it reaches `general-purpose` (evidence 13). The test keeps two lists:

- **Declared channels:** agents that declare an untrusted-content tool or `agent`, each named with the role that needs it.
- **Terminal only:** agents whose only untrusted-content and outbound path is the terminal, each named with the environment control it relies on.

| Agent | Before | After | List and reason |
|---|---|---|---|
| 12 open agents | All three legs; private data also reached other chats | All three; for the six with `agent`, also the reach of `general-purpose` (RES-2) | Declared channels: research in the integrated browser, run code and Pester, and build the repository (owner) |
| `software-engineer-contoso` | All three, through its `security-reviewer` delegate and its terminal | All three, through the terminal only; a handoff can still move its conversation to any agent (RES-4) | Terminal only: one of the three controls under *Security* |
| `spec-completion-controller` (out of scope) | All three, through unbounded delegation | Unchanged | Declared channels: delegation is its role; containment rests on Decision 0025's external profile |
| `spec-work-implementer` (out of scope) | Terminal only | Unchanged | Terminal only: Decision 0025's containment profile |
| `spec-completion-reviewer`, `quarantined-reader` (out of scope) | No leg beyond reading | Unchanged | None |

The test classifies declared tools only, and it is not containment: it proves that no agent outside the two lists declares a channel. Files an agent reads may carry injected text whatever it declares.

## Security

### `software-engineer-contoso` (task 4.2)

- **Subagent path closed by tooling:** no `agent`, so no subagent in either harness; no `vscode/runCommand`.
- **No tool list can contain a terminal.** Contoso's terminal can still reach the network (`curl`, `Invoke-WebRequest`). These controls can contain it:
  1. VS Code's Copilot-harness sandbox, with `chat.agent.sandbox.enabled` on, `chat.agent.sandbox.network.allowNetwork: false`, `chat.agent.sandbox.allowUnsandboxedCommands: false`, and `chat.agent.sandbox.credentials.authenticategit` and `…authenticategh` off, checked with `/sandbox policy`. It needs macOS 15+, glibc Linux or WSL2 with `bubblewrap` 0.5.0+, or Windows 11 25H2+ (experimental). It covers terminal commands and their children, not tools that start no process, and Contoso holds none of those.
  2. A Dev Container (Docker) without network, or with that sandbox inside.
  3. A dedicated Windows account whose outbound traffic a firewall blocks: Decision 0025's pattern, measured by `Test-RunContainment.ps1`.
- The body, the `description`, and the README say so (TM-06): Contoso holds no network tool, but its terminal and its handoffs remain outbound channels until an environment control is in place. The residual stays open until then (owner: document).
- **The mandatory independent review** is no longer a subagent dispatch. Contoso offers its *Run Security Review* handoff and, before it does, warns that the handoff moves the conversation into an agent with web, browser, and terminal. The same holds for *Design Concept Needed* to `software-architect`. The owner keeps both handoffs and re-confirmed that choice after the threat model (TM-04): the handoff tool accepts any target agent and any prompt, so a Contoso conversation is one confirmation away from any agent, not only the two named ones.
- In the Copilot harness, handoffs appear only with `chat.agentHost.handoffs.enabled` on. Without it, switching agents by hand has the same effect, and the body says so.

### Browser, chat tools, and MCP (task 4.3)

- **Browser:** all 12 open agents keep reading and interaction (owner: research needs a real browser, because automated requests are often blocked and consent dialogs need clicks). VS Code isolates a page the agent opens in a private, in-memory session without the cookies or storage of other tabs. An agent reaches a signed-in page only when the user selects *Share with Agent* and confirms; access is revocable, and autopilot declines share requests (assumption A-1). Contoso has no browser.
- **Chat tools:** the three cross-chat tools leave all 13 agents. The four current-chat tools stay on the 12 open agents.
- **MCP:** `useMcp` leaves all 13, so `unrestrictedMcpBaseline` becomes empty. A server an agent needs later gets named tool IDs per agent, which the security test can check (backlog).
- **Reach:** these removals bound direct calls only. For the six agents that keep `agent`, `general-purpose` still offers every removed tool (RES-2). QR3 counts declarations, not reach.

### Threat model of 2026-12-31

The Security Reviewer advised against signing off the first version of this record and kept every planned removal. Where each finding lands:

| Finding | Severity | Addressed in |
|---|---|---|
| TM-01 delegation reach | Critical | RES-2, accepted; evidence 13 |
| TM-02 and TM-03, machine-local | Critical, High | RES-1, accepted; specifics only in the local report until remediated, because this repository is public |
| TM-04 handoff tool | Medium | RES-4; TBD-7 |
| TM-05 trifecta test | Medium | *Lethal-trifecta classification*; acceptance criterion 5 |
| TM-06 Contoso's claim | Medium | *Outputs*; acceptance criterion 10 |
| TM-07 deployed files | Medium | RES-7; acceptance criterion 19; backlog |
| TM-08 runners | Low | RES-5 |
| TM-09 authoring Instruction | Low | *Outputs*; acceptance criterion 18 |
| TM-10 `disable-model-invocation` | Low | *Non-goals*; TBD-4 |
| TM-11 aliases, TM-12 SEC-07 | Info | Evidence 13; nothing to do here |

### Residuals and the owner's decisions

| Id | Residual | OWASP LLM | Severity | Owner's decision | Control that would close it |
|---|---|---|---|---|---|
| RES-1 | The 12 open agents hold private data, untrusted pages, and outbound channels by role; through the terminal, private data is the whole account. A page carrying injected text can steer an agent to send data out through navigation, `web_fetch`, or the terminal. Two machine-local findings (TM-02, TM-03) make it easier and wider; their specifics stay in the local report until remediated | LLM01, LLM02, LLM06 | Critical | Accepted on 2026-12-31 with the threat model's evidence. The owner applies the three controls of TM-03 and keeps TM-02 as it is | Environment control (option E); the controls the local report names |
| RES-2 | The six agents holding `agent` can start built-in `general-purpose`, which offers every tool this record removes, plus GitHub MCP write tools, GitKraken git tools, Playwright and Azure MCP, tools that read and write other chats, automations, and computer use (evidence 13). `agents:` documents intent only, and the push guard reads none of the MCP write calls | LLM06, LLM02, LLM01 | Critical (Low before the threat model) | Accepted on 2026-12-31: `agent` stays on the six | Remove `agent` (D2) or an allow-list hook (D), both declined |
| RES-3 | Contoso's terminal reaches the network and the account | LLM02 | Medium | Documented (2026-12-30) | Controls 1 to 3 under *Security* |
| RES-4 | `request_agent_handoff` accepts any user-invocable agent, or the default agent, with a model-written prompt that arrives as a user turn after one confirmation (evidence 16). VS Code adds it to the 10 agents that declare front-matter handoffs, all but `legal-researcher`, `qc-inspector`, and `tax-researcher`. For Contoso it re-opens, one confirmation away, everything this record closes | LLM01, LLM06 | Medium; Critical if a handoff card can be accepted without a click (TBD-7) | Contoso keeps both handoffs (re-confirmed on 2026-12-31); users read the target and the prompt on every card | Drop the front-matter handoffs, which drops the tool; a contained reviewer (backlog) |
| RES-5 | The push guard reads `createAndRunTask`'s inline task, but not `runTask`, `runNotebookCell`, `runTests`, a task or notebook that a file tool writes, or an MCP call (evidence 15). That is the same class as a script run by its path from the terminal, which the guard allows too | LLM06 | Low | The runners stay (2026-12-31) | Push-guard coverage, or removing the runners |
| RES-6 | `codeInterpreter`, `vscode/installExtension`, and `vscode/runCommand` resolve to no tool in the Copilot harness (evidence 14). They are removed regardless, and stay reachable through `general-purpose` (RES-2) | n/a | None for direct use | n/a | n/a |
| RES-7 | The surfaces bind only while the deployed agent files are intact. The account can write them, every agent in scope keeps a terminal, and `Test-CopilotAtelier` reports a modified agent file only as a warning (evidence 17). An injected agent can widen any agent's list for every later chat | LLM01, LLM04 | Medium | Statement and README note in this change; the severity change goes to the backlog (agent) | Report a modified agent file as an error; run `Test-CopilotAtelier` after a session that read untrusted content |

## Tests (task 4.4)

Each changed expectation is written first and must fail for the stated reason.

| File | Change |
|---|---|
| `AgentRuntimeToolNames.Tests.ps1` | Replace the open baseline with per-surface expectations: `workbench`, `engineering`, and `design` agents declare the `web` pair, the search pair, the ask pair, `browser` with all ten `vscodeBrowser/*` tools, and the four `chat` tools; none declares a deny-list tool. Contoso keeps the contained checks and also holds no `agent`. A map assigns each of the 17 agents a surface, so a new agent must be classified. |
| `CustomizationSecurity.Tests.ps1` | `unrestrictedMcpBaseline = @()`. New trifecta test with the two lists of *Lethal-trifecta classification*. Every agent that declares an untrusted-content tool or `agent` must be on the declared-channel list (13 names); every other terminal holder must be on the terminal list (Contoso and `spec-work-implementer`); each entry carries its reason. Both lists are shrink-only: an agent that left its class fails until it is removed, and a deleted agent fails until its entry goes. An unknown namespace counts as a declared channel. The test states that it is not containment. |
| `SharedLifecycle.Tests.ps1` | New counts and hashes for the 13 agents, from *Per-agent surfaces*. |
| `SoftwareEngineerAgent.Tests.ps1` | 66 → 55; assert the absence of the deny list; keep the existing positives. |
| `SoftwareArchitectAgent.Tests.ps1` | Add: holds no `agent`; keep the runner withholding and the lifecycle tools. |
| Contoso (new cases, in `AgentRuntimeToolNames` or a new file) | No `agent`; no `vscode/runCommand`. Neither the `description` nor the body claims that Contoso has no outbound channel. The body names the terminal residual, the three controls, and the warning that a handoff can reach any agent. |
| `copilot-authoring.instructions.md` (a content test, in an existing or new file) | The Instruction no longer asks agents for the agent-host session tools, and it says that only the Local harness enforces `agents:` and the `disable-model-invocation` override. |
| `ClientAdapters`, `Unit/Private/ClientAdapterFrontmatter`, `Unit/Public/Get-CopilotAtelierClientAdapter` | New expectations for the three variants (emitted tools, unsupported counts, no withheld `agent` for `software-architect`). |
| `ClientAdapterRuntime` | C1 to C3 for the three recomposed variants; receipts updated. |
| `AgentBestPractices.Tests.ps1` | Unchanged; the two MCP paragraphs only shrink their bodies. |

## Copilot CLI variants (task 4.5)

The prediction comes from `ConvertTo-CopilotAtelierClientAgent.ps1`, which emits the mapped tools and the line "N source capabilities have no counterpart here". The implementation measures it.

| Variant | Emitted tools | Unsupported count | Hash | Needed |
|---|---|---|---|---|
| `software-engineer` | Unchanged: `ask_user`, `edit`, `execute`, `glob`, `grep`, `read`, `todo`, `web_fetch` | Falls by 11 | Changes | C1 to C3 (free). The new receipt records C1 to C3; B1 to B8 stay bound to the old hash in history and run again only on the owner's yes and cap. With C1 to C3 alone, the claim reads `RuntimeVerified` for loading and the tool surface, the same claim the other two variants make |
| `troubleshooter` | Unchanged | Falls by 11 | Changes | C1 to C3 (free) |
| `software-architect` | Unchanged | Falls by 8; the "Withheld on purpose: agent" line disappears | Changes | C1 to C3 (free) |

The VS Code receipt of `software-engineer` goes stale with the source file. Re-recording it is free and optional; its claim stays `StructurallyChecked`.

## What users notice (task 4.6)

Planned `CHANGELOG.md` entry under `[Unreleased]`, `### Changed`:

> - **Breaking:** The Custom agents hold only the tools their roles use. The twelve research, writing, review, and engineering agents drop `list_sessions`, `get_session_context`, and `set_workspace`, so no agent can list or read your other chats or move a chat to another folder. They drop `useMcp`, so no agent reaches the MCP servers you configured; select no agent to use them. And they drop the Local-harness tools `github`, `web/githubRepo`, `web/githubTextSearch`, `codeInterpreter`, `vscode/extensions`, `vscode/installExtension`, and `vscode/runCommand`. `career-coach`, `training-writer`, `software-architect`, and `software-engineer-contoso` no longer start subagents. `software-engineer-contoso` asks for its mandatory security review through its *Run Security Review* handoff and warns that a handoff moves the conversation out of its boundary. Its description no longer claims that it has no outbound channel, and its README names what can contain its terminal. The Customization authoring Instruction no longer asks agents for the agent-host session tools. Every agent keeps web fetch, the integrated browser, the terminal, and the test tools it had. In the Copilot harness and the Copilot CLI, only the three chat tools and those four agents' subagents disappear; in the Local harness, the removed tools disappear too.

Commit type `feat(agents)!:`, and the pull-request title carries the `!`. Predicted version: the next `7.0.0` preview, not 8.0.0. GitVersion runs in ContinuousDelivery mode and `v7.0.0-preview0001` is the newest tag. A throwaway clone confirms this before the merge (brief, *Finish*).

## Failure modes

| Id | Failure | Detection | Response |
|---|---|---|---|
| F1 | A workflow needs a removed tool (for example `github` in a Local chat) | The tool is not offered | The agent says so and uses `gh` in the terminal, or the user selects no agent; restoring a name is a one-line revert |
| F2 | The runtime drops a kept name | The free probe and the pairing test | Fix the name in the same change |
| F3 | A test still pins an old count or hash | The suite goes red | Updated test-first in the same change |
| F4 | A variant no longer composes | The composer throws | Cannot happen through removal alone; `software-architect` still meets read, edit, execute, search, and `ask_user` |
| F5 | Contoso's handoff is absent in the Copilot harness | `chat.agentHost.handoffs.enabled` is off | The body tells the user to switch agents by hand, with the same warning |
| F6 | A new tool namespace appears | The classifier treats unknown namespaces as network (as today) | Fails closed until it is classified |
| F7 | The probe shows a lost runtime tool beyond the decided removals | QR6 | Stop and ask the owner; never ship a silent loss |
| F8 | An injected agent widens a deployed agent's tool list | `Test-CopilotAtelier` warns `ModifiedFile` | Redeploy; the backlog item makes it an error (RES-7) |
| F9 | A delegated call reaches a removed tool through `general-purpose` | No test detects it (RES-2, accepted) | Accepted residual; D2 or D would close it |

## Edge cases

- Agents that keep `browser` keep all ten `vscodeBrowser/*` names, because the pairing rule demands it.
- The four agents without `agent` declare `agents: []`, matching `legal-researcher`.
- The order of the remaining entries stays as it is. The per-agent hash covers order.
- No Prompt declares `tools:`, so `PromptToolExpansion` cannot fire. No Prompt references a removed tool.
- Contoso inlines the `software-engineer` body verbatim (`AgentInheritance.Tests.ps1`). This record changes only `software-engineer`'s front matter, so that block is unaffected. Contoso's own overlay changes.
- In the Copilot harness, three delegation pairs cannot run today (evidence 3). This record does not fix that, and it keeps `disable-model-invocation` (TM-10, TBD-4).

## Performance

No performance requirement. Fewer declared tools never enlarge a request. In the Copilot harness the removed names were mostly inert already.

## Observability

- Each failing test names the agent, its surface, and the extra or missing tool.
- `Get-CopilotAtelierClientAdapter -Name <agent> -Client copilot-cli` lists each variant's emitted, withheld, and unsupported tools.
- The free offline probe prints the runtime tools each changed agent is offered in the agent host; the report keeps it.
- The agents README carries the surface table.
- Where a sandbox exists, `/sandbox policy` shows what contains a session.
- After a session that read untrusted content, `Test-CopilotAtelier` warns when a deployed agent file changed (RES-7).

## Rollback

`git revert` of the implementation commit restores all 13 lists, the tests, the README, the receipts, and the changelog. No data and no migration are involved. A redeploy or `Update-CopilotAtelier` applies the result. The composer is deterministic, so a revert restores the old variants byte for byte and their old receipts bind again; the implementation verifies that once. This record would then be superseded.

## Acceptance criteria

1. Each of the 13 agents' `tools:` equals its row in *Per-agent surfaces* as a set, and `SharedLifecycle.Tests.ps1` pins its count and hash.
2. No agent file of the 17 contains a deny-list tool, and a test enforces it.
3. `unrestrictedMcpBaseline` is empty, and no agent yields `UnrestrictedMcp`.
4. Exactly six in-scope agents hold `agent`, each with the `agents:` list of its row. `career-coach`, `training-writer`, `software-architect`, and `software-engineer-contoso` hold no `agent` and declare `agents: []`.
5. The trifecta test passes with the two lists of *Lethal-trifecta classification*: 13 declared-channel names and 2 terminal-only names, each entry with its reason. It fails when an unlisted agent enters either class, when a listed agent leaves its class, and when a listed agent no longer exists. It states that it is not containment.
6. `AgentRuntimeToolNames.Tests.ps1` checks every agent against its surface; no test still demands the common baseline.
7. Every changed expectation was red first for its stated reason; the report quotes the reasons.
8. The three CLI variants are recomposed. C1 to C3 pass on the installed Copilot CLI, and their receipts carry the new hashes. `troubleshooter` and `software-architect` remain `RuntimeVerified`; B1 to B8 are not run without the owner's yes and cap.
9. The free offline probe shows each changed agent offered the same runtime tools as before, minus exactly the three cross-chat tools and, for the four agents, the delegation tools. Any other difference is reported to the owner before the merge.
10. Contoso's `description` and body no longer claim that it has no outbound channel. The body holds no subagent dispatch, routes its mandatory review through the handoff with a warning that a handoff can reach any agent, and names its terminal residual and the three controls. The README agrees, and tests pin all of it.
11. `security-reviewer` and `technical-writer` no longer advise MCP tools, and each body stays within its budget baseline.
12. The agents README and a partial-supersession note in Decision record 0026 match this record.
13. The changelog entry, the commit type, and the pull-request title are as in *What users notice*.
14. A throwaway clone predicts a `7.0.0` preview.
15. Focused detached Pester over `AgentRuntimeToolNames`, `CustomizationSecurity`, `SoftwareEngineerAgent`, `SoftwareArchitectAgent`, `SharedLifecycle`, `AgentInheritance`, `ClientAdapters`, `Unit/Private/ClientAdapterFrontmatter`, `Unit/Public/Get-CopilotAtelierClientAdapter`, `ClientAdapterRuntime`, and `QA` reports 0 failed, with the unit suites also run under Windows PowerShell 5.1. The full gate `./build.ps1 -Tasks build, test` reports 0 failed, markdownlint reports 0 issues, and the Memory Bank health check reports 0 errors.
16. One independent review of the finished diff, with every Blocker and Major resolved.
17. The Critical finding in `activeContext.md` names RES-1 to RES-7 as accepted or open, and keeps the specifics of the two machine-local findings out of the repository.
18. `copilot-authoring.instructions.md` no longer asks agents for the agent-host session tools. It says that only the Local harness enforces `agents:` and the `disable-model-invocation` override, and it names the hook setting the current VS Code documentation names. A test pins the first two.
19. The agents README states that the surfaces bind only while the deployed agent files are intact, and recommends `Test-CopilotAtelier` after a session that read untrusted content.
20. No tracked file and no commit message of this change names the specifics of TM-02 or TM-03.

## Open questions

| Id | Question | Owner | Blocking |
|---|---|---|---|
| TBD-1 | Which of `codeInterpreter`, `vscode/installExtension`, `vscode/runCommand`, the test runners, and the notebook tools are live in the Copilot harness | Answered for direct use (evidence 14): the runners and the notebook tools are live; the other three are not | No |
| TBD-2 | Does the push guard read a VS Code task definition or a notebook cell? | Answered (evidence 15): RES-5, Low | No |
| TBD-3 | A paid B1 to B8 run on the new `software-engineer` variant | Owner | No |
| TBD-4 | Three delegation pairs that `disable-model-invocation` blocks in the Copilot harness (evidence 3). Keep the flag (TM-10), and correct the bodies of `devops-training-writer`, `research-analyst`, and `troubleshooter` so they stop promising those subagents | Owner, backlog | No |
| TBD-5 | All 17 Prompt files, `/simpler` and `/deeper` among them, must become Skills before February 2027 | Owner, backlog | No |
| TBD-6 | A contained, reply-only reviewer agent for Contoso | Owner, backlog | No |
| TBD-7 | Can a handoff card be accepted without a click? If so, RES-4 is Critical | Owner, live check | No |
| TBD-8 | Does the agent host run `PreToolUse` hooks for VS Code client tools such as `createAndRunTask`? If not, the guard's blocks in evidence 15 do not happen live | Owner's yes for a live check in a throwaway repository with a local bare origin | No |
| TBD-9 | The controls of the two machine-local findings | Owner, outside the repository; the repository part gets its own brief once the owner's part is done (local report) | No |

Assumptions flagged for expert review:

- **A-1:** the isolation of agent-opened browser pages and the share model come from the VS Code documentation of 2026-12-15 and were not measured here.
- **A-2:** which removed names are inert was observed in two Copilot-harness chats on VS Code 1.151.1, with `software-architect` and with `security-reviewer` selected (evidence 4 and 14).
- **A-3:** the trifecta test classifies declared tools only. A terminal counts as all three legs, so the terminal-only list relies on environment controls the test cannot see.
- **A-4:** the list of `general-purpose`'s tools is that subagent's own transcription of its tool definitions, corroborated by the installed extensions and the configured MCP servers; it was not read from the runtime.

## Rulings

The interview ran from 2026-12-30 08:22 UTC to 2026-12-31 13:42 UTC. Each ruling of that interview carries the date the interview started, because the times of the single answers were not recorded. The rulings after the threat model were given on 2026-12-31.

| Date | Topic | Who | Ruling |
|---|---|---|---|
| 2026-12-30 | Scope | owner | The twelve open agents plus `software-engineer-contoso` |
| 2026-12-30 | Clients | owner | VS Code Copilot harness for 11 agents; Copilot CLI for `software-engineer`, `troubleshooter`, and `software-architect`; Local not used |
| 2026-12-30 | Agents left unticked (`qc-inspector`, Contoso) | owner | Treated as used: every removal asked |
| 2026-12-30 | Interview depth | agent | A named subset, because the change is a reversible breaking change to an existing contract |
| 2026-12-30 | Cross-chat tools | owner | Remove from all 13 |
| 2026-12-30 | MCP | owner | Remove `useMcp` from all 13, after the explanation of the five configured servers |
| 2026-12-30 | Local-only tools | owner | Remove the seven from all 13 |
| 2026-12-30 | Browser, web, terminal, test tools | owner | Every working agent researches in an interactive browser, runs code and Pester, and builds its repository |
| 2026-12-30 | Shape | owner | Today's list minus the removals; no agent gains a tool |
| 2026-12-30 | `software-architect` | owner | No runners (Decision 0022) |
| 2026-12-30 | Delegation | owner | No hook; remove `agent` from `career-coach`, `training-writer`, `software-architect`, and Contoso; supersedes the earlier choice of a hook |
| 2026-12-30 | Contoso's review | owner | Keep both handoffs; the body warns that each leaves the boundary |
| 2026-12-30 | Contoso's terminal | owner | Document it and name the three controls |
| 2026-12-31 | Sign-off or threat model first | owner | Threat model first, by the Security Reviewer |
| 2026-12-31 | Delegation, after the threat model (TM-01) | owner | Keep `agent` on the six as it is, and accept RES-2 as Critical. Removing it (recommended) and an allow-list hook were declined |
| 2026-12-31 | Machine-local finding TM-02 | owner | Accepted as it is, as part of RES-1 (Critical); the specifics stay in the local report |
| 2026-12-31 | Machine-local finding TM-03 | owner | The owner applies all three controls the local report names; the repository part gets its own brief |
| 2026-12-31 | Contoso's handoffs (TM-04) | owner | Keep both, knowing that the handoff tool accepts any target and any prompt; re-confirms the ruling of 2026-12-30 |
| 2026-12-31 | Task, notebook, and test runners (TM-08) | owner | Keep them; RES-5 is Low |
| 2026-12-31 | The trifecta test (TM-05) | agent | Two lists, declared channels and terminal only, each entry with its reason; the test states that it is not containment |
| 2026-12-31 | Deployed-file integrity (TM-07) | agent | A statement and a README note in this change; reporting a modified agent file as an error goes to the backlog |
| 2026-12-31 | `disable-model-invocation` (TM-10) | agent | Kept; correcting the delegating bodies stays a backlog item |
| 2026-12-31 | Sign-off | owner | `SIGNED OFF`, accepting RES-1 and RES-2 as Critical |
| 2026-12-31 | Implementation route | owner | Brief 23 for the Software Engineer, in a new chat |

## Confirmation

- **The design:** the owner signed this record off in chat on 2026-12-31, after the Security Reviewer's threat model (*Sign-off*).
- **The implementation:** brief 23 confirms it against Acceptance criteria 1 to 20, each changed expectation red first.
- **Afterwards:** the tests keep it confirmed. `SharedLifecycle.Tests.ps1` pins each agent's tool count and hash; the surface, deny-list, and trifecta tests fail when an agent's tool list leaves its surface; and each of the three Copilot CLI receipts binds its composed variant by SHA-256.

## Sign-off

Signed off by the owner in chat on 2026-12-31 (`SIGNED OFF`), with RES-1 and RES-2 accepted as Critical.

- [ ] The owner has read this record end to end.
- [ ] The owner accepts every section or has flagged changes.
- [ ] The owner has written `SIGNED OFF` (or an equivalent) in chat.
