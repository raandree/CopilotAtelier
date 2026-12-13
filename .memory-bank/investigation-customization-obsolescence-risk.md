---
status: current
last-verified: 2026-11-11
owner: research-analyst
source: web and repository research, 2026-11-11
---

# Investigation: are Skills, Instructions, and Custom agents becoming obsolete?

**Date:** 2026-11-11 (UTC)
**Investigator:** research-analyst
**Status:** Closed; re-open at the next model generation or a material vendor change
**Slug:** investigation-customization-obsolescence-risk
**Trigger:** the video "Give Me 10 Minutes and I'll Make Your Claude 100X Better" [S1] and similar claims that Customizations no longer help, or even degrade, frontier models.

## 1. Research question

Does the evidence available on 2026-11-11 show that Customizations of the kinds CopilotAtelier ships (Instructions, Skills, Custom agents, Prompts, hooks) no longer improve, or measurably degrade, frontier coding-agent outcomes, so that the project's value proposition is at risk; and which adaptations does the evidence support?

### Scope

- **Frame (PICO):** Population: frontier coding agents (Claude Code, GitHub Copilot, Codex) on Claude 4.5 to 5.5 and GPT-5.x models. Intervention: persistent context files and Instructions, Skills, Custom agents and subagents, hooks. Comparator: the same agent without the Customization. Outcome: task success, instruction compliance, cost in tokens and steps, enforcement of must-hold rules.
- **Time horizon:** current state on 2026-11-11.
- **Inclusion:** Anthropic, GitHub, and Microsoft documentation and engineering posts; empirical studies with stated methods (arXiv preprints included, flagged as not peer reviewed); primary posts by the people the video quotes; this repository's files and recorded evals.
- **Exclusion:** commentary without a primary source, third-party marketing for downloadable "mods", forum threads.
- **Stop condition:** every checkable claim in the video has a verdict, and every load-bearing finding rests on at least two independent primary sources or is graded below Probable.

## 2. Executive summary

The evidence does not put the project's category at risk, but it does put parts of the current catalogue at risk of costing more than they return. Every vendor the project targets is expanding Skills, Custom agents, hooks, and plugins, and Anthropic's widely quoted cut of more than 80 percent of Claude Code's system prompt moved verification and code review *into* Skills instead of discarding that knowledge [S3]. What the 2026 evidence retires is always-loaded, rule-heavy, emphatic, generic, or stale text: such context shows no general task-success gain on coding benchmarks, adds cost, and is followed even when wrong. The most exposed parts of this repository are six Instructions of 1,000 lines or more, four Custom agents above GitHub's 30,000-character limit, and a 52-Skill catalogue with no recorded with/without result; the best-aligned parts are hooks and domain-specific Skills.

**Headline confidence:** Probable. **Most important caveat:** almost no controlled study covers Claude Opus 5.5 or Sonnet 5.5, the models this project declares, so the project's own paired evals have to settle each artifact.

## 3. Findings

### F1: the video paraphrases Anthropic guidance and argues for leaner Customizations, not for none · Established

**Statement.** The video's advice traces to Anthropic's Claude Code best practices [S2], the July 2026 context-engineering post [S3], and posts by Boris Cherny [S19] and Thariq Shihipar [S18]. It recommends plain prompts, a pass/fail check, and simpler instruction files ("you want to simplify these instructions"), and it promotes Claude Code "mods", which are themselves a plugin Customization type [S17].

**Evidence.** Citation audit of the video's checkable claims: 17 claims, 13 verified, 4 mismatch, 0 not found.

| # | Video claim | Verdict | Primary source and note |
|---|---|---|---|
| 1 | Boris Cherny shared his prompt on October 6 | VERIFIED | [S19] 2026-10-06 20:15 UTC |
| 2 | The post reached about 1.4 million views | VERIFIED | [S19] 1,523,992 views at fetch on 2026-11-11 |
| 3 | "I'm surprised that people are surprised" | VERIFIED | [S19] "I am surprised that people are surprised this is how I prompt Claude." |
| 4 | "Back in Sonnet 3.5 days, your prompt mattered a lot" | VERIFIED | [S19] wording "Back in the Sonnet 3.5 days" |
| 5 | Talk to Claude like a coworker; no secret to prompting | VERIFIED | [S19] a personal post, not Anthropic documentation |
| 6 | Karpathy is "one of the leading people at Anthropic" | MISMATCH (F4) | [S20] "Personal update: I've joined Anthropic." on 2026-05-19; "leading" is unsupported; November status unconfirmed |
| 7 | Karpathy: "My prompts are getting shorter and dumber" | VERIFIED | [S21] Hacker News comment, 2026-11-01 |
| 8 | Thariq: effort "depends a lot on how in the loop I want to be" | VERIFIED | [S18] 2026-09-25 |
| 9 | Higher effort makes more assumptions on your behalf | VERIFIED | [S18]; levels `low` to `max`, `medium` the Opus 5.5 default [S10] |
| 10 | Opus 5.5 reviews its own work, so "check your work" only adds cost | MISMATCH (F5) | Stated for Opus 5 [S7]; Sonnet 5.5 guidance adds a verification paragraph at `low` effort [S9] |
| 11 | "Give Claude something it can run that comes back pass or fail" | VERIFIED | [S2] |
| 12 | A fresh session makes a good critic | VERIFIED | [S2] "A second session is also the easiest independent reviewer you can get." |
| 13 | Anthropic deleted more than 80 percent of its own instructions in July 2026 with "no measurable loss" | VERIFIED | [S3] scope: Claude Code's system prompt for Opus 5 and Fable 5 class models; "or better" is not stated |
| 14 | The old advice "no longer holds up in 2027" | MISMATCH (F4) | [S2] "Every one of these was good advice when it was written"; the year is wrong |
| 15 | IMPORTANT and ALL CAPS in `CLAUDE.md` no longer help | VERIFIED | [S2] "piling on emphasis mostly makes Claude over-apply the rule." |
| 16 | Chats go cold after 60 minutes | MISMATCH (F4) | [S16] one-hour cache only for the main conversation on a subscription; five minutes otherwise |
| 17 | Memories became automatic | VERIFIED | [S4] "Auto memory is on by default in local sessions."; [S3] |

**Counter-evidence.** None located that the video misstates Anthropic's thesis; four details are wrong.

**Caveats.** The transcript came from the requester; the video itself was not watched.

### F2: vendors are expanding Customization, and the 80 percent cut moved content into Skills · Established

**Statement.** Anthropic, GitHub, Microsoft, and the Agent Skills standard all present Skills, Custom agents, hooks, and plugins as supported, growing mechanisms.

**Evidence.** Anthropic "moved verification and code review into their own skills that Claude Code could selectively call" and advises that Skills "encode particular opinions, knowledge, or best practices that are particular to you, your team, or product" [S3]. Claude Code documentation maps recurring needs to `CLAUDE.md`, Skills, subagents, hooks, and plugins, including "A second repository needs the same setup" → plugin [S5]. GitHub supports Skills in the Copilot app, CLI, cloud agent, code review, VS Code, Visual Studio, and JetBrains, and calls the specification "an open standard, used by a range of different AI systems" [S24]. VS Code ships an Agent Customizations editor and a Customization Marketplace in preview [S22].

**Counter-evidence.** No deprecation located. The churn is format and runtime migration: VS Code flags unusable Customizations as "Migrations", and hooks "can require manual migration to the shared Copilot runtime" [S22].

**Caveats.** Vendor documentation shows platform direction, not effectiveness.

### F3: always-loaded context files show no general success gain on coding tasks and add cost · Probable (cost: Contested)

**Evidence.** Gloaguen et al. tested four agent and model pairs (Claude Code with Sonnet 4.5, Codex with GPT-5.2 and GPT-5.1 mini, Qwen Code): "providing context files does not generally improve task success rates, while increasing inference cost by over 20% on average" [S28]. Developer-written files gained 2.4 points (p = 0.21), at most 19 percent extra cost, and helped every agent except Claude Code. A two-agent ablation on Claude Code and Codex (288 runs) found context strategy "does not measurably move correctness", bounded to 10 to 15 points [S29]. Anthropic cut its own system prompt by more than 80 percent with no measurable loss [S3].

**Counter-evidence.** With `AGENTS.md`, median runtime fell 28.64 percent and output tokens 16.58 percent at comparable completion (10 repositories, 124 pull requests) [S30].

**Caveats.** These studies score task resolution, not adherence to process conventions, which most of this project's Instructions target. Their models are one generation older than Opus 5.5.

### F4: Instructions stay behaviorally potent, in both directions · Established

**Evidence.** "Instructions in the context files are well followed": a tool named in the file was used 1.6 times per task against fewer than 0.01 otherwise [S28]. Agents follow such guidance "more often than not, but adherence splits sharply between instructions followed consistently and those never respected" [S31]. On Claude Code with `claude-opus-5`, a policy was followed 78.0 percent of the time when prescriptive, 77.2 percent when explanatory, and 64.2 percent when conditional [S32]. Agents act on stale instructions; Claude Sonnet 5.5 needed about two extra tool calls per run on a stale test command, and no agent repaired the file [S33]. One system-prompt line limiting text length caused "a 3% drop for both Opus 4.6 and 4.7" on one eval and was reverted [S12]. In this repository, the contributor-calibration Instruction raised a 17-case private eval from 52.1 to 100 percent on `claude-opus-5`, while an explicit language rule made behavior worse and was dropped [R1].

**Counter-evidence.** None located for "Instructions have no effect".

**Implication.** "Instructions are no longer relevant" is refuted. "Every line has an effect, so every line needs a reason and a test" is supported.

### F5: curated, focused Skills help on 2026 models; generic, exhaustive, overlapping, or self-generated ones do not · Probable

**Evidence.** SkillsBench, 87 tasks and 18 model-harness pairs: curated Skills lifted the mean pass rate from 33.9 to 50.5 percent [S34]. On Claude Code with Opus 4.7, Codex with GPT-5.5, and Gemini CLI with Gemini 3.1 Pro they added 18.2 to 24.8 points, while model-written Skills scored 8.1 to 11.5 points *below* no Skills. Gains were smallest in software engineering (+11.6 points); one Skill per task gave +18.0, four or more +10.1; compact Skills +19.0 against comprehensive documentation +0.7 (only 5 tasks). Skills hurt in 13 of 87 tasks when they prescribed a heavyweight pipeline, displaced a stronger default strategy, or pointed at a solver the agent could not debug. A controlled replication on a SkillsBench subset found +26.7 to +36.0 points for GPT-5.5 [S35]. Two same-job Skills loaded together dropped rule-following from 93 to 99 percent to 61 to 62 percent; one merged file with one worked example restored 96 to 99 percent [S36]. A documentation Skill was never invoked in 56 percent of Vercel's cases and scored no better than no documentation, 53 percent each [S37]. Anthropic's Skill guidance starts from "Claude is already very smart" and asks of each paragraph whether it justifies its token cost [S11]; only the name and description load until a Skill is relevant [S14].

**Counter-evidence.** Vercel's result shows discovery, not content, can erase a Skill's value. The replication reuses SkillsBench tasks, so the two benchmarks are not fully independent.

**Caveats.** No study measured this project's Skills.

### F6: dilution from irrelevant and competing rules is supported; a pure length effect is contested · Contested

**For.** Anthropic: "Files over 200 lines consume more context and may reduce adherence" [S4], and context is "a finite resource with diminishing marginal returns" [S13]. On writing tasks with Claude Sonnet 5.5, the best tested instruction file held 20 to 40 items, and the compliance of relevant items fell from 0.91 in a 40-item file to 0.05 with a 3,200-item pool loaded; "irrelevant rules drawn from real context files reduce language-model compliance" [S38]. IFScale: the best of 20 models reached 68 percent accuracy at 500 instructions [S40].

**Against.** A factorial study of 1,650 Claude Code sessions (Sonnet 4.6, Opus 4.6 and 4.7) found no detectable effect of file size, position, architecture, or contradictions, with Bayes-factor support for the size null; within a session, the odds of compliance fell about 5.6 percent with each generated function [S39].

**Synthesis.** Length alone is not shown to hurt a single salient rule at moderate sizes. Irrelevant, overlapping, and conflicting rules, with the tokens and steps they induce, do.

### F7: must-hold rules belong in deterministic hooks, not stronger wording · Established

**Evidence.** Anthropic separates prompts, `CLAUDE.md`, and Skills (the model decides) from hooks, deny rules, and managed settings (the harness enforces): "If you keep adding emphasis to a CLAUDE.md line and Claude still misses it, that's a sign the line belongs in a hook" [S2], and "To block an action regardless of what Claude decides, use a PreToolUse hook" [S4]. Agents "never refuse to contribute in AI-banned repositories under any condition we tested" [S41].

**Project fit.** Decision record 0016 already enforces the house rules with hooks [R4].

### F8: prompting guidance is model-specific and sometimes reverses between models · Probable

**Evidence.** Anthropic: "Where a technique names a specific model, treat it as measured on that model and re-check it against your own evals before applying it to another" [S6]. Verification instructions "cause over-verification on Claude Opus 5" [S7], while Sonnet 5.5 at `low` effort needs an added verification paragraph [S9]. Removing "think carefully" lines on Opus 5.5 made replies start sooner "with no clear decline in the quality of the reply" [S8]. Anthropic now gates "model-specific changes" to their target model [S12]. Model updates "can alter skill marginal utility" [S42], and a wording style "chosen for one agent cannot be assumed to transfer to another" [S32].

**Project fit.** Decision record 0029 lists Opus 5.5 first and Sonnet 5.5 second, so one Instruction can be right for one and wrong for the other.

### F9: distribution is becoming a commodity; the moat moves to measured, governed content · Probable

**Evidence.** Marketplace installs in VS Code [S22], `gh skill` on GitHub [S24], "Build a skill once and use it across any skills-compatible agent" [S26], and plugins for "a second repository" [S5]. This project already ships an Agent Plugins 1.0 manifest (Decision record 0023).

**Caveats.** Raised by the adversarial review, not by the video.

### F10: native memory now overlaps the Memory Bank's design · Probable

**Evidence.** Claude Code auto memory is on by default and loads only "the first 200 lines or 25KB" as an index [S4, S15], the same index-first pattern as the Memory Bank index. Decision record 0015 keeps native memory role-gated [R4]. GitHub Copilot's memory features were not investigated.

## 4. Exposure of CopilotAtelier

Measured on commit `67921da` with `Get-CopilotAtelierFootprint` and file counts [R3]; byte figures are file sizes, not observed loading.

| Area | Measurement | Applies | Exposure |
|---|---|---|---|
| Always-applied Instructions | 4 files, 23,196 bytes, 43 to 109 lines each, 1 emphasis keyword | F3, F4, F6 | Low for size; Pre-flight and Post-flight work unmeasured |
| Skill descriptions | 57,753 bytes; 24 of 52 Skills fall past a 30,000-character catalogue budget, mitigated by the Skill index | F5 | Medium |
| File-scoped Instructions | 6 files of 1,000 to 1,399 lines; `CHANGELOG.md` matches 3 files totalling 97,494 characters; `markdown.instructions.md` cites linter rules 64 times and asks for 80-character lines while `.markdownlint.jsonc` disables MD013 | F5, F6, [S43] | High |
| Skills | 52; median 282 lines; 11 of 400 lines or more; 13 ship `scripts/`; 36 lack a trigger-query set; none has a recorded with/without result [R2] | F5 | Medium: format supported, catalogue unmeasured |
| Custom agents | 17; 4 prompt bodies above GitHub's 30,000-character limit [S25] (43,773; 43,377; 35,720; 35,019); 10 open with a role sentence | F2, F5 | High for the 4; low for role sentences |
| Hooks | 11 files; 14 `HookSdkRuntime` tests fail after the 2026-11-11 VS Code update [R2] | F7, F2 | High priority: best-aligned asset, currently unverified |
| Model declarations | Opus 5.5, then Sonnet 5.5 (Decision record 0029) | F8 | Medium: no per-model regression set |

**Worked cost example.** In VS Code chat, the always-applied Instructions plus the 15,000-character Skill catalogue budget come to about 38,000 characters, roughly 9,500 tokens. Over a 100-call session on Claude Opus 5.5 that is one cache write and 99 cached reads, about $0.24 (24 AI credits), or about $0.52 with the `research-analyst` Custom agent active. Method: 4 characters per token and GitHub's rates of $5.00 per million cache-write and $0.20 per million cached-input tokens [S27]. The prefix is cheap; the 20 percent cost rise in [S28] came from extra steps, so the induced work of Pre-flight and Post-flight is the cost to measure.

## 5. Adaptation plan

Ordered by risk and dependency; each step names the check that proves it done.

1. **Re-verify the hook backstop before trimming any safety text.** Fix the 14 failing `HookSdkRuntime` tests and repeat the live push-guard check. Done when the suite passes and an unmarked push is denied (F7).
2. **Measure before cutting.** With the `agent-evals` Skill, run paired with/without evals on Opus 5.5 and Sonnet 5.5, reporting pass rate, tokens, and duration together: first the Pre-flight and Post-flight lifecycle on 20 to 50 real tasks, then the ten most-used Skills, then the four largest file-scoped Instructions. Done when each has a recorded delta and a regression set gates the next model change at pass^k (F3 to F5, F8).
3. **Remove what the evidence already condemns.** Replace linter-rule restatements with a pointer to the validator (`changed-file-validation`, hooks), as VS Code advises: "Don't duplicate rules enforced by formatters or linters" [S23]. Resolve the MD013 conflict. Split each 1,000-line Instruction into a core under 200 lines (non-inferable conventions, gotchas, exact check commands) plus on-demand Skills or references. Deduplicate the three Instructions that all match `CHANGELOG.md`. Done when the regression set holds and the footprint shrinks (F5, F6).
4. **Bring the four large Custom agents under 30,000 characters.** Keep tool restrictions, model arrays, handoffs, and role gates; move method text into Skills. Done when the existing size test passes without its baseline (F2).
5. **Retire old-model idioms.** Drop emphasis outside safety text, "think hard" and "keep going" phrasing, and conditional wording for policies; state each must-follow policy directly or move it to a hook. Done when a scan finds none outside safety text (F4, F6 to F8).
6. **Re-tier the Skill catalogue.** Invest in Skills that carry non-inferable procedure with scripts and verifier-facing detail; measure, then slim or merge, Skills that restate general engineering method; merge same-job pairs into one file with one worked example; give heavy Skills an applicability boundary and a light fallback; add trigger-query sets for the 36 uncovered Skills. Do not generate Skills wholesale with a model (F5).
7. **Gate guidance per model.** Record each model-specific rule with the model it was measured on, and re-run the regression set with every Decision record that changes models (F8).
8. **Reposition the project.** Treat distribution as a commodity; make measured value, deterministic enforcement, footprint budgets, and cross-harness mapping the product (F9).
9. **Keep the Memory Bank for curated decisions and handoffs.** Leave preferences to native memory, and measure whether routine Memory Bank and `promptHistory.md` updates earn their induced cost (F10).

## 6. Evidence table

| # | Claim | Tier | Confidence | Primary sources | Counter-evidence |
|---|---|---|---|---|---|
| F1 | The video condenses Anthropic guidance; 4 of 17 details wrong | 1 | Established | S2, S3, S18, S19, S20, S21 | None |
| F2 | Vendors expand Customization; content moved into Skills | 1 | Established | S3, S5, S22, S24, S26 | Format and runtime migrations |
| F3 | Context files: no general success gain, extra cost | 1 | Probable; cost Contested | S28, S29, S3 | S30 |
| F4 | Instructions remain potent, for good and ill | 1 | Established | S28, S31, S32, S33, S12, R1 | None |
| F5 | Curated focused Skills help; poor Skills do not | 1 | Probable | S34, S35, S36, S37, S11, S14 | S37 (discovery) |
| F6 | Irrelevant load dilutes; pure length contested | 2 | Contested | S4, S13, S38, S40 | S39 |
| F7 | Must-hold rules need hooks | 1 | Established | S2, S4, S41 | None |
| F8 | Guidance is model-specific | 1 | Probable | S6, S7, S8, S9, S12, S42, S32 | None |
| F9 | Distribution commoditized | 2 | Probable | S5, S22, S24, S26 | None |
| F10 | Native memory overlaps the Memory Bank | 2 | Probable | S4, S15 | Copilot not investigated |

## 7. Divergences and open questions

1. **Reasons versus compliance.** Anthropic says reasons help Claude generalize [S6]; on `claude-opus-5` explanatory wording was no more compliant than prescriptive [S32]. Resolve with a micro-test on this project's own policies.
2. **Length.** [S4] and [S38] against [S39] (F6).
3. **Efficiency.** More cost [S28] against less runtime [S30] (F3).
4. **Role sentences.** Anthropic recommends one: "Even a single sentence makes a difference" [S6]; a 2023 study found personas did not improve factual accuracy [S44]; a 2026 preprint disputes a similar null result from the Wharton Generative AI Lab [S45]. Cheap to keep and cheap to test.
5. **Examples.** Anthropic dropped tool-usage examples because they "constrain" exploration [S3]; one worked example drove rule retention across merged Skills [S36]. The purposes differ; test per Skill.
6. **Open.** Karpathy's employment in November 2026 is not confirmed beyond his May 2026 post [S20].
7. **Open.** The cost and return of Pre-flight and Post-flight per Substantive turn are unmeasured (`activeContext.md`, Carried forward).

## 8. Methodology

- **Frame:** PICO; five-phase loop (scope, source, verify, synthesize, deliver).
- **Source tiers:** vendor documentation and engineering posts (3), arXiv preprints (2), staff posts (8, used only as statements of their authors), repository records.
- **Search:** arXiv API (7 queries, 3 identifier batches), direct documentation indexes (`llms.txt`), Wayback availability API; a background research agent ran Hacker News Algolia and Brave searches and reported 10 claims, each re-fetched and re-read here before use.
- **Languages:** English only.
- **Triangulation:** Established requires at least three independent primary sources; vendor statements count as evidence of vendor practice, not of effect size.
- **Citation audit:** video claims 17 | verified 13 | mismatch 4 | not found 0.
- **Adversarial review (devils-advocate-review).** Surviving: (1) premise: distribution is commoditizing, see F9; (2) alternative: no evidence that most of this catalogue beats no Customization on current models, so the burden of proof shifts to each artifact, see plan step 2; (3) consequence: trimming before the hook backstop is re-verified risks a silent security regression, see plan step 1. Resolved: older-model evidence (score 4; caveat kept, several 2026 studies use Sonnet 5.5 and Opus 5) and the claim that the video argues for no Customization (score 5; it argues for simpler ones). Sycophancy log: 2 of 5 conceded, at most 1 consecutive, deflections reframe 1 and authority 1, premise attack forced at rounds 1 and 5. Recommendation: revise; applied.

## 9. Known limits

- The video was not watched; its transcript came from the requester.
- X posts were read through `api.fxtwitter.com` and Wayback, not on x.com.
- Not investigated: GitHub Copilot memory, OpenAI and Cursor prompting guidance, sources outside English.
- Full text read for 8 papers; the others from abstracts. Preprints are not peer reviewed.
- Most controlled studies predate Opus 5.5 and Sonnet 5.5.
- Token counts use a 4-characters-per-token heuristic; footprint figures are file sizes.
- Goes stale at the next model generation or vendor guidance change; re-check by 2027-02 or with the next Decision record that changes models.
- Next research action: plan step 2 on the Pre-flight and Post-flight Instructions.

## 10. References

Full provenance, SHA-256 digests, and claim anchors: [investigation-customization-obsolescence-risk-sources.md](investigation-customization-obsolescence-risk-sources.md). All accessed 2026-11-11.

- [S1] Peverelli, C., "Give Me 10 Minutes and I'll Make Your Claude 100X Better", YouTube @wearenocode, 2026-11-05. Tier 8, leads only.
- [S2] Anthropic, "Best practices for Claude Code", code.claude.com, undated. Tier 3.
- [S3] Shihipar, T., "The new rules of context engineering for Claude 5 generation models", claude.com blog, 2026-07-24. Tier 3.
- [S4] Anthropic, "How Claude remembers your project", code.claude.com. Tier 3.
- [S5] Anthropic, "Extend Claude Code", code.claude.com. Tier 3.
- [S6] Anthropic, "Prompting best practices", platform.claude.com. Tier 3.
- [S7] Anthropic, "Prompting Claude Opus 5", platform.claude.com. Tier 3.
- [S8] Anthropic, "Prompting Claude Opus 5.5", platform.claude.com. Tier 3.
- [S9] Anthropic, "Prompting Claude Sonnet 5.5", platform.claude.com. Tier 3.
- [S10] Anthropic, "Effort", platform.claude.com. Tier 3.
- [S11] Anthropic, "Skill authoring best practices", platform.claude.com. Tier 3.
- [S12] Anthropic Engineering, "An update on recent Claude Code quality reports", 2026-04-23. Tier 3.
- [S13] Anthropic Engineering, "Effective context engineering for AI agents", 2025-09-29. Tier 3.
- [S14] Anthropic Engineering, "Equipping agents for the real world with Agent Skills", 2025-10-16. Tier 3.
- [S15] Anthropic Engineering, "The components of agent memory", 2026-11-06. Tier 3.
- [S16] Anthropic, "How Claude Code uses prompt caching", code.claude.com. Tier 3.
- [S17] Anthropic, "Mods reference", code.claude.com. Tier 3.
- [S18] Shihipar, T., "Using Claude Code: Spending your effort", 2026-09-25. Tier 8.
- [S19] Cherny, B., X post 2107565388250874193, 2026-10-06. Tier 8.
- [S20] Karpathy, A., X post 2056753169888334312, 2026-05-19. Tier 8.
- [S21] Karpathy, A., Hacker News comment 50323111, 2026-11-01. Tier 8.
- [S22] Microsoft, "Agent customization overview", code.visualstudio.com. Tier 3.
- [S23] Microsoft, "Custom instructions", code.visualstudio.com. Tier 3.
- [S24] GitHub, "About agent skills", docs.github.com. Tier 3.
- [S25] GitHub, "Custom agents configuration", docs.github.com. Tier 3.
- [S26] Agent Skills, "What are Agent Skills?", agentskills.io. Tier 3.
- [S27] GitHub, "Models and pricing for GitHub Copilot", docs.github.com. Tier 3.
- [S28] Gloaguen, T. et al., "Evaluating AGENTS.md: Are Repository-Level Context Files Helpful for Coding Agents?", arXiv:2602.11988v3, 2026. Tier 2.
- [S29] Khatri, P., "Do Context Files Help Coding Agents? A Two-Agent Ablation Study on Real Repositories", arXiv:2607.27250v1, 2026. Tier 2.
- [S30] Lulla, J. L. et al., "On the Impact of AGENTS.md Files on the Efficiency of AI Coding Agents", arXiv:2601.20404v2, 2026. Tier 2.
- [S31] Voria, G. et al., "Do They Do as They Are Told?", arXiv:2611.13709v1, 2026. Tier 2.
- [S32] Tsuchida, R. et al., "Do Coding Agents Follow AGENTS.md? The Effect of Policy Wording on Instruction Compliance", arXiv:2611.04367v1, 2026. Tier 2.
- [S33] Mehtiyev, T. et al., "When Instruction Files Go Stale", arXiv:2611.09802v1, 2026. Tier 2.
- [S34] Li, X. et al., "SkillsBench: Benchmarking How Well Agent Skills Work Across Diverse Tasks", arXiv:2602.12670v4, 2026. Tier 2.
- [S35] Xu, X. and Wu, W., "Skill Availability and Presentation Granularity in Large-Language-Model Agents", arXiv:2605.31408v1, 2026. Tier 2.
- [S36] Razmara, P. et al., "One Skill Takes Over: Clashing Agent Skills and a One-File Fix", arXiv:2610.25064v1, 2026. Tier 2.
- [S37] Vercel, "AGENTS.md outperforms skills in our agent evals", 2026-01-27. Tier 5.
- [S38] Liu, Z. et al., "Curating Always-Loaded Context for LLM Agents", arXiv:2610.11007v1, 2026. Tier 2.
- [S39] McMillan, D., "Instruction Adherence in Coding Agent Configuration Files: A Factorial Study of Four File-Structure Variables", arXiv:2605.10039v1, 2026. Tier 2.
- [S40] Jaroslawicz, D. et al., "How Many Instructions Can LLMs Follow at Once?", arXiv:2507.11538v1, 2025. Tier 2.
- [S41] Yang, W. et al., "A First Look at Coding Agents' Compliance with AI Contribution Rules in Open-Source Communities", arXiv:2607.26819v1, 2026. Tier 2.
- [S42] Wang, Y. et al., "Before the Next Rollout: Diagnosing Skill Utility Shifts from Policy Updates", arXiv:2610.39358v1, 2026. Tier 2.
- [S43] dos Santos, H. V. F. et al., "Configuration Smells in AGENTS.md Files", arXiv:2606.15828v5, 2026. Tier 2.
- [S44] Zheng, M. et al., "When 'A Helpful Assistant' Is Not Really Helpful", arXiv:2311.10054v3. Tier 2.
- [S45] Mullens, D. and Shen, S., "The Arrival of AGI? When Expert Personas Exceed Expert Benchmarks", arXiv:2603.20225v1, 2026. Tier 2, weak.
- [R1] [Decision record 0027](decisions/0027-calibrate-answers-to-the-contributor.md), Confirmation section.
- [R2] [activeContext.md](activeContext.md), Open findings, 2026-11-11.
- [R3] `Get-CopilotAtelierFootprint` and file counts at commit `67921da`, 2026-11-11.
- [R4] Decision records [0015](decisions/0015-keep-native-memory-role-gated.md), [0016](decisions/0016-enforce-house-rules-with-hooks.md), [0023](decisions/0023-adopt-agent-plugins-1-0.md), [0029](decisions/0029-declare-claude-opus-5-5-and-sonnet-5-5.md).

## 11. Replication log

See [investigation-customization-obsolescence-risk-querylog.md](investigation-customization-obsolescence-risk-querylog.md).

## 12. Disclaimer

This dossier summarizes openly available information as of 2026-11-11 and this repository's own records. Confidence grades reflect the evidence located here; newer models or vendor guidance can supersede them. Plan steps that touch safety enforcement need the owner's explicit decision.
