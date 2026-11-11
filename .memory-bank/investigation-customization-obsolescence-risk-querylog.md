---
status: current
last-verified: 2026-11-11
owner: research-analyst
source: session tool log, 2026-11-11
---

# Query log: customization obsolescence risk

Replication log for [investigation-customization-obsolescence-risk.md](investigation-customization-obsolescence-risk.md). Append-only. All times UTC on 2026-11-11. Digests and archive snapshots are in [investigation-customization-obsolescence-risk-sources.md](investigation-customization-obsolescence-risk-sources.md).

## Repository measurements (20:30 to 20:41)

| Step | Command or method | Result |
|---|---|---|
| Inventory | Character, line, and emphasis-keyword counts over `com.github.copilot/rules/*.instructions.md`, `com.github.copilot/agents/*.agent.md`, `skills/**/SKILL.md`, `AGENTS.md` | 18 Instructions, 17 Custom agents, 52 Skills, 11 hook files |
| Footprint | `Get-CopilotAtelierFootprint` dot-sourced from `source/` at `67921da` | Always-loaded estimate 80,949 bytes; Skill catalogue 53,540 characters against a 30,000 budget |
| Linter leakage | Regex over markdownlint rule IDs (`MD0xx`), PSScriptAnalyzer rule names (`PSAvoid…`, `PSUse…`), and the tool names `markdownlint`, `PSScriptAnalyzer`, `yamllint` per Instruction | `markdown` 64, `powershell` 18, `yaml` 13 |
| Eval coverage | `$uncoveredSkillBaseline` in `tests/SkillTriggerCoverage.Tests.ps1`; `skills/**/evals/evals.json` | 36 of 52 Skills uncovered; one one-case eval file |
| Agent bodies | Characters after the closing frontmatter delimiter | 43,773; 43,377; 35,720; 35,019; 27,074 |

## Web queries (20:34 to 20:46)

| # | Engine | Query | Kept |
|---|---|---|---|
| 1 | arXiv API | `ti:"AGENTS.md"` | 5 results; S28, S30, S32, S43 |
| 2 | arXiv API | `ti:SkillsBench` | 2 results; S34, S35 |
| 3 | arXiv API | `abs:"context files" AND abs:agents`, newest first, 30 | S29, S31, S33, S38 |
| 4 | arXiv API | `id_list` batch 1 (15 identifiers) | Abstracts for 1 to 3 |
| 5 | arXiv API | `id_list` batch 2: 2605.10039, 2607.26819, 2507.11538 | S39, S40, S41 |
| 6 | arXiv API | `abs:persona AND abs:"system prompt" AND abs:performance`, newest first | S44, S45 |
| 7 | arXiv API | `abs:"agent skills"`, newest first, 40 | S36, S42 |
| 8 | arXiv API | `abs:emphasis AND abs:prompt AND (abs:capital OR abs:uppercase OR abs:"all caps")` | 2 results; one on letter casing, reviewed, not cited |
| 9 | arXiv API | `(abs:"model update" OR abs:"model upgrade" OR abs:"model version") AND abs:prompt AND abs:agent` | 15 results; none kept |
| 10 | arXiv API | `id_list` batch 3 (7 identifiers) | Abstracts for 6 and 7 |
| 11 | Direct | `platform.claude.com/llms.txt`, `code.claude.com/docs/llms.txt` | Located S2 to S11, S16, S17 |
| 12 | Direct | `anthropic.com/engineering` index | Located S12, S15 |
| 13 | Direct | `raw.githubusercontent.com/microsoft/vscode-docs/...` | 5 failures (HTTP 404) |
| 14 | GitHub CLI | `gh api repos/microsoft/vscode-docs/contents/docs` | Failure (HTTP 403, SAML) |
| 15 | Direct | `code.visualstudio.com/docs/agent-customization/*`, `docs.github.com` pages, `agentskills.io/home` | S22 to S27 |
| 16 | Direct | YouTube watch page and oEmbed for `izSnNPynvps` | S1 metadata |
| 17 | Wayback availability API | 28 cited URLs | 24 snapshots; 4 none |

## Background research agent (20:31 to 20:43, reported)

A read-only research subagent checked the video's claims and reported these queries; every source it found and this dossier cites was re-fetched and re-read above before use.

| Engine | Queries |
|---|---|
| Hacker News Algolia | `Boris Cherny prompt`; `bcherny prompt`; `"Sonnet 3.5 days"`; `"shorter and dumber"` (found S21); `Karpathy Anthropic` (zero hits since 2026-08-30); user profile `karpathy` |
| Brave | `Boris Cherny "surprised that people are surprised" prompt`; `Anthropic deleted more than 80% of Claude Code instructions no measurable loss on our coding evaluations` (found S3); `Karpathy "prompts are getting shorter and dumber"`; `Thariq Shihipar "effort level depends a lot on how in the loop I want to be"` (found S18); `Andrej Karpathy joins Anthropic 2026`; `"Give Claude something it can run that comes back pass or fail"`; `Claude memory now automatic announcement 2026 automatically remembers`; two further queries returned HTTP 429 |
| DuckDuckGo HTML, Bing | Five variants of the Cherny and 80 percent queries; no parsable results |
| Mojeek, xcancel | HTTP 403 and HTTP 451 |
| fxtwitter API | Status reads for S19, S20, and the Cherny "Prompt" post |
| Wayback availability API | 16 lookups |

## Reproduce

1. Fetch each URL in the sources file and compare the SHA-256 prefix; a mismatch means the page changed, so compare against the Wayback snapshot.
2. Re-run queries 1 to 10 against `http://export.arxiv.org/api/query`; newer submissions will appear at the top of the sorted queries.
3. Re-run the repository measurements at `67921da` (`git worktree add` keeps the working tree untouched).
