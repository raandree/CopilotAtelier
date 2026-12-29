---
status: accepted
date: 2026-12-29
last-verified: 2026-12-29
owner: software-engineer
source: brief 21, 21-cli-tool-approval.prompt.md; owner ruling of 2026-12-29; measurements of 2026-12-29 on Copilot CLI 1.0.125
---

# Make the Copilot CLI's tool pre-approval opt-in

## Context and problem statement

Since #8 (2026-05-08), `Install-CopilotAtelier` set `COPILOT_ALLOW_ALL=1` at
User scope, without asking, so that the agents run without questions in a
non-interactive Copilot CLI. Every update set it again, also after an
installation with `-SkipCopilotCliEnvironment`, and an explicit `0` or `false`
was replaced. Copilot CLI 1.0.125 documents the variable as the environment
form of `--allow-all-tools`: every CLI started with it runs every tool call
without asking, whichever agent it runs. Finding R09-01 of brief 09's review
named the default as one of the reasons the troubleshooter could act on
untrusted log text without a question.

Measured on 2026-12-29 on Copilot CLI 1.0.125, Prox1, against a loopback fake
model, so no request reached a paid model. The model asked for a shell command,
a file edit, and a `web_fetch`:

| Run | `COPILOT_ALLOW_ALL` | Shell | Edit | `web_fetch` |
|---|---|---|---|---|
| `copilot -p` | absent, `0` | refused | refused | refused |
| `copilot -p` | `1`, ` Yes `, `true` | ran | ran | ran |
| `copilot -p` | `maybe` | the CLI refused to start | | |
| `Start-CopilotCliHome`, as published | `1` | refused | refused | refused |
| `Start-CopilotCliHome -AllowAllTools`, as published | `1` | ran | ran | ran |
| `Start-CopilotCliHome -AllowAllTools`, as published | absent | refused | refused | refused |

- Each refusal read "Permission denied because no interactive user response
  was available". The fetch went to `https://example.com/`: the CLI refuses
  loopback, private, and link-local addresses whatever the approval.
- `maybe` stopped the CLI with "invalid value 'maybe' for COPILOT_ALLOW_ALL",
  listing true, 1, yes, on, y, false, 0, no, off, and n.
- Without `-Agent` named, PowerShell bound the first of the CLI's long
  options, such as `--output-format`, to the launcher's positional `-Agent`,
  and the CLI exited: "a value is required for '--agent <agent>'".
- In PowerShell 7.6, `[Environment]::SetEnvironmentVariable($name, $null,
  'User')` left an empty value in the registry; `[NullString]::Value` removed
  it in Windows PowerShell 5.1 and PowerShell 7 alike.

## Decision outcome

- `Install-CopilotAtelier` and `Setup-CopilotSettings.ps1` leave the variable as
  it is unless `-AllowAllCopilotCliTools` is passed. `Update-CopilotAtelier`
  never passes it. The change of a default makes the release 7.0.0.
- While the User-scope value is one the CLI reads as on, installation, update,
  and uninstallation leave it and warn: the warning names the variable, what it
  does, and the command that removes it (owner, 2026-12-29). No version recorded
  that it set the value, so a value of the user's own cannot be told apart.
- `-AllowAllCopilotCliTools` turns it on at User scope and in the session. A
  value the CLI reads as on stays, exactly `true` too; any other is replaced by
  `1` and named. On Linux and macOS, where .NET keeps no User-scope variables,
  only the session changes, and a warning says so.
- `-SkipCopilotCliEnvironment` stays accepted for the scripts and 107 test calls
  that pass it: it reads and writes nothing, and it is an error together with
  `-AllowAllCopilotCliTools` before anything is written.
- Every read and the one write of the User scope go through the private
  `Invoke-CopilotAtelierEnvironmentVariable`, which the tests replace with an
  in-memory environment, so no test touches the real one.
- The switch is named `-AllowAllCopilotCliTools`, after what it grants (agent,
  2026-12-29).
- The README's `Start-CopilotCliHome` always clears the variable, and its
  `-AllowAllTools` passes `--allow-all-tools` for that one run, so the switch
  still grants what it names on a machine without the variable. A CLI option
  that PowerShell binds to `-Agent` stops it with a message that says to name
  `-Agent` (agent, 2026-12-29, for the owner's review).

## Consequences

- A `copilot -p` run is refused every tool call that needs approval, unless it
  passes the CLI's `--allow-tool` or `--allow-all-tools`, runs through the
  launcher with `-AllowAllTools`, or the user opted in with
  `-AllowAllCopilotCliTools`.
- Machines installed before 7.0.0, Prox1 included, stay pre-approved until the
  user runs the removal command; every installation, update, and
  uninstallation warns until then, also where the user set it on purpose.
- How an interactive session asks was not measured: it needs a person at the
  terminal.
- The trust of the working directory that exactly `true` adds comes from the
  CLI's help; no run measured it.
- On Windows the write of the User scope is the one line no test runs.

## Confirmation

The context *When choosing whether the Copilot CLI asks before a tool call* of
`tests/Unit/Public/Install-CopilotAtelier.Tests.ps1`, the `COPILOT_ALLOW_ALL`
blocks of the Update and Uninstall suites, the launcher context of
`tests/ClientAdapters.Tests.ps1`, and case C7 of
`tests/ClientAdapterRuntime.Tests.ps1`, which runs where the standalone CLI is
installed and skips elsewhere.
