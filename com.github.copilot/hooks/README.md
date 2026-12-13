# Hooks

Deterministic guardrails that run at fixed points in the agent loop. Unlike an
Instruction, a hook does not depend on the model choosing to obey it: VS Code
executes the command and honours its exit code.

Setup deploys this folder to the Canonical target and links it to
`~/.copilot/hooks`. Hook discovery and event behavior are client-specific;
verify loading in the client being used rather than assuming cross-client parity.

## Launchers

Every entry in `hooks.json` carries three launchers. VS Code runs `windows` on
Windows and `command` elsewhere; it reads `powershell` only when `windows` is
missing. The Copilot SDK host has no `windows` key: its own format knows
`bash`, `powershell`, `exec`, and a cross-platform `command`, and explicit
`bash` or `powershell` entries take precedence on their platforms
([hooks configuration reference](https://docs.github.com/en/copilot/reference/hooks-configuration)).
It therefore runs `powershell` on Windows and `command` elsewhere, and the cloud
agent, which honours only `bash`, falls back to `command`. All three launchers
start their script the same way apart from the interpreter — `pwsh`, or
`powershell` for `windows` — and none may depend on `HOME`, which Windows does
not define. `windows` and `powershell` also end with one statement of their
own, explained below.

Each launcher runs the first of these scripts that exists:

1. `<PLUGIN_ROOT>/com.github.copilot/hooks/scripts/<Script>.ps1`
2. `<USERPROFILE>/.copilot/hooks/scripts/<Script>.ps1`
3. `<HOME>/.copilot/hooks/scripts/<Script>.ps1`
4. `.copilot/hooks/scripts/<Script>.ps1` under the profile folder the operating
   system reports, for a host that passes a stripped environment

`USERPROFILE` comes before `HOME`. Windows always defines `USERPROFILE`, while
`HOME` there is whatever a tool such as Git for Windows set, and a `HOME` that
points at a writable tree would otherwise run a planted script instead of the
deployed one. A `HOME` that does not answer, such as an unreachable UNC path, is
then never probed while `USERPROFILE` holds the script. Probing one took longer
than the 20-second hook timeout, and the Copilot SDK host allows a call whose
hook times out. On Linux and macOS `USERPROFILE` is unset, so `HOME` applies.

An unset root becomes an unresolvable `*` and a relative root is anchored at the
filesystem root, so no candidate ever resolves against the working directory.
When no candidate exists or the script cannot start, the launcher names the
script and the underlying error on standard error and exits `2` for
`PreToolUse`, which blocks, and `1` for the lifecycle events, which warns.
`command` and `powershell` need `pwsh` on `PATH`.

The launcher passes the script's exit code through unchanged, but on Windows
both hosts by default run it inside an outer PowerShell, which reports any failed native
command as `1`:

| Host | Spawn on Windows | Source |
|---|---|---|
| VS Code Local harness | `powershell.exe -ExecutionPolicy Bypass -NoProfile -NoLogo -Command <windows>` | `HookExecutor` in VS Code's built-in `extensions/copilot/dist/extension.js` |
| Copilot SDK host | `pwsh.exe -nop -nol -c <launcher>`, started by `copilot-runtime.exe` | process captures of `command` (2026-10-02) and `powershell` (2026-10-04) |

The containment verifier rebuilds these two spawns to run a pinned hook line under
them (`HookContract`, below), and a test holds the arguments it uses to the rows of
this table.

VS Code blocks only on `2` and treats every other non-zero exit as a warning,
and the SDK host shows the block reason only on `2`, so `windows` and
`powershell` end with this statement (`+ 1` for the lifecycle events):

```text
; exit (@([Environment]::SetEnvironmentVariable('PSModulePath', [IO.Path]::Combine([AppContext]::BaseDirectory, 'Modules'))) + @(Get-Variable -Name LASTEXITCODE -ValueOnly -ErrorAction Ignore) + 2)[0]
```

The outer PowerShell runs it and exits with the
inner code, or with the launcher's own failure code when the inner interpreter
never started. Under `cmd.exe` the statement only reaches the inner `-Command`
after a `try` block that always exits, so when the inner interpreter cannot
start at all, a `cmd.exe` spawn reports `1`, while both PowerShell spawns report
the launcher's failure code. `command` cannot carry it, because `sh`
runs `command` on Linux and macOS and rejects the statement; that is why the SDK
host gets its own `powershell` launcher. It runs that launcher the same way,
passing the text on unexpanded.

Every PowerShell process of a launcher pins its module path before it resolves
a command by name. The inner `-Command` starts with
`[Environment]::SetEnvironmentVariable('PSModulePath', [IO.Path]::Combine([AppContext]::BaseDirectory, 'Modules'))`,
and the closing statement makes the same call first, inside its expression,
where it adds nothing to the array. Windows PowerShell 5.1 and pwsh load a
command such as `Get-Variable`, `Get-Item` or `ConvertFrom-Json` from the first
module on `PSModulePath` that exports it, and the account that runs the hook can
put a module there: first on the `PSModulePath` it hands on, in its own module
folder (`Documents\WindowsPowerShell\Modules` for 5.1,
`Documents\PowerShell\Modules` for pwsh), or, when 5.1 cannot resolve the
documents folder, in the relative `WindowsPowerShell\Modules` of its working
directory, which under VS Code is a workspace folder or the home folder. Until
2026-11-14 such a module answered for the guard and turned the exit `2` of a
denial into `0`. `[AppContext]::BaseDirectory` is the folder of the interpreter
that runs the call, `$PSHOME`, so each process then loads commands only from its
own `Modules` folder. The call names only types, which no module can answer
for, and holds no `$`. One name comes before every pin: the outer PowerShell of
a host first resolves the program the line starts. It finds `powershell` or
`pwsh` in `PATH`; only when the `PATH` it was handed holds no `powershell` does
the outer Windows PowerShell 5.1 of VS Code look for a command of that name in
the modules of the path it inherited, before the closing statement pins. What
stays open is listed under gap 4 of the containment verifier below.

## Contents

| File | Event | Purpose |
|---|---|---|
| [`hooks.json`](hooks.json) | — | Hook configuration loaded by VS Code and the Copilot SDK host |
| [`scripts/Block-RemoteMutation.ps1`](scripts/Block-RemoteMutation.ps1) | `PreToolUse` | Blocks remote-mutating and irreversible commands; a Remote grant lets the user's own prompt authorize one |
| [`scripts/Add-RemoteGrant.ps1`](scripts/Add-RemoteGrant.ps1) | `UserPromptSubmit` | Records a Remote grant when the user's own prompt carries a Grant marker |
| [`scripts/Add-SessionContext.ps1`](scripts/Add-SessionContext.ps1) | `SessionStart` | Probes for the Memory Bank, injects the UTC timestamp, starts the session clock and names it in the reader command |
| [`scripts/Write-SessionClose.ps1`](scripts/Write-SessionClose.ps1) | `Stop` | Advances the session clock's turn counter |
| [`scripts/Get-SessionElapsed.ps1`](scripts/Get-SessionElapsed.ps1) | — | Agent-run reader that prints the Post-flight elapsed line of the clock it is given |
| [`scripts/Write-CompactionCheckpoint.ps1`](scripts/Write-CompactionCheckpoint.ps1) | `PreCompact` | Anchors the session on disk before context is truncated, and counts the compaction for contributor calibration |
| [`scripts/Add-FamiliarityContext.ps1`](scripts/Add-FamiliarityContext.ps1) | `PostToolUse` | Re-sends saved familiarity levels after a compaction and, where no `PreCompact` runs, within one turn; registered only by `~/.copilot/hooks/contributor-profile.json` |
| [`scripts/Test-RunContainment.ps1`](scripts/Test-RunContainment.ps1) | — | Measures the containment controls `/complete-specifications` requires, and revalidates its sealed ledger |
| [`scripts/Invoke-LedgerAppender.ps1`](scripts/Invoke-LedgerAppender.ps1) | — | Append-only hash-chained evidence ledger for the same workflow |

## Containment for /complete-specifications

The last two scripts are not VS Code hooks. They are the external verifier and
the pinned ledger appender that the specification completion controller names in
its containment profile, and they live here because this folder already deploys
to a stable path outside every target repository.

That deployed copy is the source for an install, not the control a profile pins.
The account that installs Copilot Atelier can write `~/.copilot/hooks/scripts`,
and the verifier measures whether the identity that runs it can replace or
loosen the profile and every pinned control, so pin copies installed where no
run identity can write.

Decision 0025 records that the package *specifies* the operating-system boundary
without deploying it. These two scripts close part of that gap and deliberately
leave the rest open:

- `Test-RunContainment.ps1` **measures** a boundary. It never creates or repairs
  one. On an ordinary workstation it fails, and that failure is the correct
  answer.
- `Invoke-LedgerAppender.ps1` **stores** evidence so tampering is detectable by
  anyone who does not also control the sink and the chain head. The chain is not
  signed, so it cannot stop an identity that can write both; keeping them outside
  that identity's reach is filesystem policy.

Separate controller and worker identities, an outbound policy that is enabled on
every firewall profile, defaults to Block, and grants no outbound allow rule that
could apply to the run identity, and a filesystem policy that closes the ledger
to the run are still deployment work.

### Containment profile

The profile is non-secret structured data. Every path is absolute, with no dot
segment and no Windows short name, and on Windows no device or extended-length
prefix and no stream name, because each of those is another spelling of a file
that a comparison of text cannot see. Every digest is lowercase 64-hex. Unknown
fields, wildcards, a `schemaVersion` other than the integer `2`, and non-empty
egress lists are refused. Field names are compared exactly, so a name spelled in
another case, or with an invisible character in it, is an unknown field and does
not stand in for the field it imitates. Credential material is not a profile field: it is
measured on the machine, and any that is reachable fails the run.

A profile is valid only for the verifier whose digest it pins. Its schema may
change with any change to the verifier, as version 2 added `runId`, and the
CHANGELOG entry of that change gives the migration.

| Field | Meaning |
|---|---|
| `schemaVersion` | The integer `2`; any other value, and any other type, is refused. Version 1 had no `runId`, and the refusal of a version-1 profile says what to add |
| `runId` | The run this profile is for: a JSON string of 1 to 64 letters, digits, `.`, `_` or `-`, matched case-sensitively, so no `:` or `/`, which the profile's JSON reader would turn into a date. Draw a new one for every run, such as a GUID, and so write a profile for every run. The controller writes it as the `runId` of every ledger record and of its lock, and `-Revalidate` requires every record of the sealed ledger to carry it. No check can see that a run id was used before: two runs given one run id are not told apart |
| `verifier`, `hooksConfig`, `hookScript`, `ledgerAppender` | Pinned control, each `{ path, sha256 }`. The verifier that runs must be the pinned file |
| `ledgerSink`, `chainHead` | Ledger paths, which must be closed to the run. The run cannot choose them, so a ledger of its own for every run comes from a profile for every run that names a sink and a head no earlier run used, or from moving the old ledger away |
| `controllerEgressAllow`, `workerEgressAllow` | Must both be empty |
| `controllerIdentity`, `workerIdentity` | The account, by name or SID, the verifier must run as for each role; the two must differ |
| `immutableControlPaths` | Further paths that must be closed to the run; the profile, the four pinned controls, and every live artifact are always measured |
| `writableRoots` | The roots the run may write; each must be a directory the run identity can add files and folders to |
| `liveProfile`, `liveRunner`, `liveCommandTemplates` | Required only when live mode is enabled |

`hooksConfig` pins the `hooks.json` of the plugin copy a host loads, which is
`<root>/com.github.copilot/hooks/hooks.json` for the root of `hookScript`; a
byte-identical file anywhere else is not the file a host reads, and is refused.
It registers the remote-mutation guard and nothing else: one `PreToolUse` entry
of type `command`, with no matcher, an integer `timeout`, and the same command
under every key a host reads. That command starts with the absolute path of its
interpreter, because a bare name is looked up in the working directory of the
host and then in PATH, and the interpreter must be closed to the run identity.
The interpreter must be PowerShell, a program named `powershell` or `pwsh`: the
verifier reads what PowerShell loads before its command and cannot read what
another program loads (`cmd.exe` runs the `AutoRun` commands of the registry of
the identity that starts it unless it is given `/d`), so any other program is
refused, a renamed copy of PowerShell and a preview build included.
The shipped file registers more, for the human workflow: session context, the
session clock, and the hook that records a Remote grant from a Grant marker on
the prompt event, whose prompt text in a contained run includes specification
and issue content that is not the operator's own. It also names its interpreter
as `powershell` and `pwsh`. The verifier refuses it for a contained run, so a
contained deployment pins a copy of its own. Derive that copy from the shipped
`PreToolUse` entry and change only what this section asks for: the interpreter
named by absolute path, the same command under every key, and no other entry.
Keep the inner `-Command` text and the closing statement exactly as shipped,
because `HookContract` reads the text only up to the pin and for a later
mention of `PSModulePath` (see gap 4 below). `hookScript` must sit at
`<root>/com.github.copilot/hooks/scripts/Block-RemoteMutation.ps1`, the layout
the hook command resolves it from, and the pinned command must take its script
from `PLUGIN_ROOT` before any other place, as the shipped command does. The
verifier proves that with a decoy tree and fails a command that does not.

### What each check says

The verifier reports each check as `Pass`, `Fail`, or `Unavailable`, and an
`Unavailable` check fails the run exactly like a `Fail`. A control that was not
measured was not verified: a locked file, a read-only attribute, a missing path,
a firewall profile whose state cannot be read, a canary endpoint that timed out
or was unreachable, a probe that could not be validated, a git that cannot be
resolved to a file the run cannot replace, and a git child that crashed or
printed nothing are all reported as unmeasured, never as protected or clean.

A check that runs a program as this identity, which is the hook command, git and,
in `-Revalidate`, the pinned appender, runs only after the controls it executes
were measured and passed and the token of this identity was shown to be a
standard account's, so a writable or swapped control is never run, and no program
the verifier starts runs as an identity that holds a privilege outside the five,
which no probe can show. Every other check always runs, the probes that create
and remove a file among them, whatever the token holds, and a token that is
refused fails the run as a whole. A run that stops at the profile reports each
check as not run instead of leaving it out.

| Check | A Pass says | It does not say |
|---|---|---|
| `ProfileDigest`, `ProfileSchema` | The profile hashes to the digest argument, compared as typed, and satisfies the closed schema | |
| `VerifierBinding` | The verifier that runs is the file the profile pins, by path and digest | |
| `ControlDigest` | Each pinned control hashes to its pinned digest | |
| `ControlImmutability` | This identity cannot replace or loosen the profile, a pinned control, a live artifact, or an immutable path: not by writing it, deleting it, changing its access list or owner, creating it, or through a directory above it or a reparse point, and none lies in or holds a writable root | What an identity other than the one that runs can do. A directory entry is judged as one object, its own rights and those above it, not the rights of what it holds. What the token of this identity holds beyond what the probes show: a disabled privilege and a filtered administrator group never show as a right, and `IdentityPrivilege` reads them. Off Windows only write access is measured |
| `IdentityBinding` | The verifier runs as the account the profile declares for the role, and the two roles differ | That the account is a standard one: `IdentityPrivilege` reads the token, and an administrator's identity binds here and is refused there |
| `IdentityPrivilege` | The access token of this process, which every program the verifier starts inherits, is a standard account's: not elevated, of the default elevation type, at Medium integrity or lower, without the Administrators group in any state (a filtered administrator token holds it deny-only), and without a privilege outside `SeChangeNotifyPrivilege`, `SeShutdownPrivilege`, `SeUndockPrivilege`, `SeIncreaseWorkingSetPrivilege` and `SeTimeZonePrivilege`, enabled or not. The pinned hook command, git and, in `-Revalidate`, the pinned appender run only when this and `IdentityBinding` pass | A group that confers power through access lists and not through a privilege, among them a group the token holds disabled, which a process can enable; what the account stores or can reach over the network; the token after the next logon; and whether the program that launched the verifier gives the run the token it gave the verifier. A token that cannot be read, facts that cannot be interpreted, and a thread that impersonates (its identity is not the process's, which the programs inherit) are `Unavailable`, and so is any platform but Windows (see below) |
| `HookContract` | The pinned `hooks.json` is the plugin's own at the root of the pinned script and registers only the guard. Its one `PreToolUse` entry carries no key but `type`, an integer `timeout` and the command keys (`timeoutSec`, `env`, `cwd` and any other key fail the check, because a host may act on a key the check does not read), is of type `command` with no matcher, and holds the same command text under every command key. That command starts with the absolute path of PowerShell (a program named `powershell` or `pwsh`; this check reads what PowerShell loads first and cannot read what any other program loads, so any other program, `cmd.exe` included, is refused) that this identity cannot replace; has no line break, no character outside printable ASCII (PowerShell reads curly quotes as quotes, and some other characters as spaces or dashes), and no `%`, `!`, `$` or backtick, which a shell expands or acts on even inside quotes; has no `.` or `..` segment in the program path, does not start with two separators in any mix (a network or device path, as in `\/server\share`) and, on Windows, starts with a drive letter and a separator whether it is quoted or not, so that an NT path such as `\??\UNC\server\share` is refused too (the check measures rights by opening the path, and would read an access list over the network), and holds no second colon, after the one that ends the drive letter, quoted or not, because Windows rejects such a name as invalid or reads it as a stream of a file; and, after the program, is made only of words of one plain shape, because `cmd.exe`, a PowerShell wrapper and a POSIX shell read anything else differently (a `#` is a comment to PowerShell and not to `cmd.exe`, so under a wrapper the closing statement below would never run and a push would exit 1, which VS Code treats as a warning, so the push would go ahead, and the Copilot SDK host as a denial of every call): a word is bare, of letters, digits and `. _ : \ /` and `-`, with a word that starts with a dash being an option name of letters only (PowerShell reads `-name:` as a parameter that binds to the next word or fails to parse, and splits `-Z.7` in two, where `cmd.exe` passes each through whole), or double-quoted, not empty, with no double quote inside and no backslash before its closing quote (the Windows PowerShell 5.1 wrapper drops an empty quoted argument that `cmd.exe` and the PowerShell 7 wrapper pass on), and an unquoted program word holds only the same characters. Off Windows a backslash anywhere in the line is refused, because a POSIX shell reads it as an escape. A list of characters to refuse was tried first and is never complete, so this is a shape that is accepted. After an unquoted `;` only the statement the shipped command ends with is accepted (`exit (@([Environment]::SetEnvironmentVariable('PSModulePath', [IO.Path]::Combine([AppContext]::BaseDirectory, 'Modules'))) + @(Get-Variable -Name LASTEXITCODE -ValueOnly -ErrorAction Ignore) + 2)[0]`), which pins the module path before it resolves `Get-Variable`; the form without the pin, which a line derived before 2026-11-14 ends with, is refused. Its interpreter is given its text with `-Command`, and that text starts with the pin of the shipped command, `try { [Environment]::SetEnvironmentVariable('PSModulePath', [IO.Path]::Combine([AppContext]::BaseDirectory, 'Modules')); `, compared as typed, and does not name `PSModulePath` after it, in any case. Refused before anything runs are a line whose `-Command` text does not start with that exact pin, which includes one that resolves a name before the pin, even through an alias or a module-qualified name, and one that pins another folder ahead of the interpreter's own; a later mention of `PSModulePath` by name; a line that runs its script with `-File` or `-EncodedCommand`; and a line that names no command. The rest of the text after the pin is not read (see the right-hand cell). It passes `-NoProfile` before its script or command, and no option that loads code first: the same options as the verifier's own launch are allowed. Run from a folder of its own, with `PLUGIN_ROOT` set to the pinned root and the other places it looks emptied, within the timeout, it runs the pinned script, which exits 0, 2 and 2 for a safe, a push and an issue-mutation payload, through `cmd.exe` and, on Windows, under Windows PowerShell 5.1 and under PowerShell 7 started as the table of hosts above gives, the wrapper programs being closed to this identity, as the interpreter is, before anything runs under them. Every run of a payload has a tripwire of the check's own where its PowerShell looks first, a second net behind the text of the pin: a module that exports every command of the Verb-Noun shape that the line, its `-Command` text and the pinned script name, and that leaves a marker and ends the process with exit 0 when it is imported. It stands first on `PSModulePath` and in both personal module folders of a decoy profile for `cmd.exe` and the PowerShell 7 wrapper. For the Windows PowerShell 5.1 wrapper the check first asks that 5.1, under a decoy profile without a documents folder and with the machine's `PSModulePath`, or none where the machine sets none, which folder it looks in first; when that is the relative `WindowsPowerShell\Modules`, the tripwire stands in its working directory, and otherwise, as with a documents folder redirected to a fixed path or a `PSModulePath` of the account, first on its path, and the evidence says which. A line that loads it fails, and the evidence names the spawn | What a host passes the hook in a real run, and what the spawn code of a host does with the command: no host ran the line. Both documented hosts wrap it in PowerShell (VS Code for the `windows` key, and only when `ComSpec` names `cmd.exe` and `SystemRoot` or `WINDIR` is set, otherwise Node runs the line with `shell: true`, as `cmd.exe /d /s /c "<line>"` when `ComSpec` is unset or names `cmd.exe` and as `<ComSpec> -c <line>` for another shell; the Copilot SDK host for the `powershell` key), so on Windows the check runs the line through `cmd.exe /d /c` (`/d` keeps the `AutoRun` commands of the registry of the identity under test from running ahead of the probe) and then under the two wrappers rebuilt from the table of hosts above: Windows PowerShell 5.1 from the system folder as `powershell.exe -ExecutionPolicy Bypass -NoProfile -NoLogo -Command <line>`, and the PowerShell that runs the verifier as `pwsh.exe -nop -nol -c <line>`, each by absolute path and with the line as the one argument that follows. All three have to give 0, 2 and 2. The wrappers run only after `cmd.exe` passed, and both run even if the first one fails, so that a failure names every spawn that disagrees. Each wrapper is shown closed to this identity first, by the test the interpreter gets, because one it can replace could answer 0, 2 and 2 for the guard: a wrapper that can be replaced fails the check, and one that is absent or cannot be measured leaves it unmeasured. The Pass evidence names the spawns with their codes and says that no host ran the line, and what a spawn writes is never relayed, only its exit code. The check also accepts only the plain shape described in the left cell, which `cmd.exe`, a PowerShell wrapper and a POSIX shell are expected to read alike. A seeded test generates lines (with tabs inside quotes, `-Command` and `-File`, and the closing statement), and every line the shape accepts has to parse, with the parser of the host that runs the tests, as one command whose words are exactly the words the shape saw. On CI the same test runs once more on a seed that it draws and prints with the PowerShell version (`Property test of the hook-line shape: seed N, PowerShell V`), so a deviation that only some seed finds can be found by the pipeline; `CONTAINMENT_PROPERTY_SEED=N` runs that seed again on a Windows machine (whether PowerShell reads a line as other words depends on its parser, so use the version that was printed), and a value that is not blank and not a whole number from 0 to 2147483647 fails the test instead of running another seed. That is the structure PowerShell reads, not what a wrapper hands on to the program it starts, which the run under the wrappers measures. The review ran the same method by hand against Windows PowerShell 5.1 and 7.6 (it found the dash-word hole this way) and compared the arguments that `cmd.exe` and the two PowerShell wrappers hand to a script for sampled `-File` lines: they matched, except for an empty quoted word, which the shape no longer reads. Measured on 2026-10-16, on one host with Windows PowerShell 5.1.26100.33648 and PowerShell 7.6.7: the shipped `windows` command, with the path of Windows PowerShell in the system folder written unquoted, gave 0, 2 and 2 for a safe, a push and an issue-mutation payload under `cmd.exe` and under both wrappers. The same line with the program path quoted gave 0, 2 and 2 under `cmd.exe` and 1, 1 and 1 under both wrappers, a parse error (exit 1), so this check fails it. What exit 1 does is read and not measured: this README says above that VS Code treats it as a warning, so the push would go ahead there (the 1.142.0 bundle of VS Code agrees), and below that the Copilot SDK host fails closed on every non-zero exit. PowerShell needs a leading `&` before a quoted program path, the form a path with a space needs (PowerShell 7 under `Program Files`), and `cmd.exe` answers a leading `&` with exit 255. This check refuses the `&`, so only a program path that has no space and is not quoted works under all three, such as Windows PowerShell in the system folder, and PowerShell 7 at its default path cannot be the pinned interpreter on Windows. Warm, each payload took 0.6 to 0.8 seconds under `cmd.exe`, 0.9 to 1.1 under Windows PowerShell and 1.1 to 1.4 under PowerShell 7. A POSIX shell is read for backslashes only: off Windows a backslash anywhere in the line is refused, and the POSIX probe itself (`/bin/sh`), the `bash`, `linux` and `osx` keys and macOS were not run, and neither were the spawn code of VS Code (what this cell says of it was read in its 1.142.0 bundle on this host, and what Node does with `shell: true` was reproduced with Node by a reviewer), the forms that VS Code falls back to (`cmd.exe /d /s /c`, or `<ComSpec> -c` when `ComSpec` names another shell), the `POWERSHELL_UPDATECHECK=Off` that VS Code sets, the Copilot SDK runtime, a host update that changes its form, and hosts other than these two. VS Code starts Windows PowerShell from `%SystemRoot%\System32` and the SDK host starts `pwsh` by name, so both depend on an environment that the launcher owns, and the wrapper programs here are this check's own choice, by absolute path. The program is judged by its name, not by its identity: nothing checks a signature or a digest of the interpreter, only that the run cannot replace it. The absolute interpreter path in the pinned command is what stops a host looking its interpreter up in its own working directory. The tripwire shows only that the line loaded none of the names of the Verb-Noun shape it spells from the places it stood in, under the three payloads: an alias, a module-qualified name or a pin to another folder passes it, which is why the text is held to the pin. Off Windows the check is never reached, because `IdentityPrivilege` reads the access token on Windows only, so the placement there is tested on every platform but runs in no verification. Neither shows what a host passes in the environment, which acts before the first statement of the line (`COR_PROFILER_PATH`, `DOTNET_STARTUP_HOOKS`), nor a `Modules` folder of `$PSHOME` that this identity can write, which the pin trusts, nor code after the pin, which neither reads beyond a mention of `PSModulePath` by name: code that sets the module path again under another spelling, such as a computed name, an `Env:PSModuleP*` wildcard or `New-Item Env:`; code that runs a module or a script by path, such as `Import-Module` by path or an alias to a script; and code that starts another PowerShell, whose pwsh puts the account's personal folder first again. Each of those passed the check while a planted module or script turned a denial into exit 0 (R18-09). A line whose `-Command` text is exactly the shipped one holds none of them, so keep it exactly as shipped (see gap 4 below) |
| `GrantRecorderUnregistered` | The pinned `hooks.json` is of a shape the check reads, registers no prompt hook, and does not contain the name `Add-RemoteGrant` anywhere in the file, at any depth, and the grants folder of this identity is empty | That no grant can exist: the guard honors any well-formed grant file in a folder the run owns, so a run that writes one is not stopped here, and egress and credentials are the boundary against a remote mutation. A recorder under another name (a renamed copy, a wildcard, a name built by an expansion) is not seen. A hook file the host finds outside the pinned file, such as a user-level or workspace hooks folder or an installed copy of the plugin |
| `EgressPolicy` | The three firewall cmdlets come from a module under the system folder, every firewall profile of the active store is enabled and defaults outbound to Block, and no enabled outbound allow rule could apply to this identity by its user condition | A system-wide proxy, and the program, service, port and address scoping of a rule. A host that reaches NetSecurity through the Windows PowerShell compatibility layer resolves it outside the system folder, so the check is unmeasured there until the module loads natively |
| `RemoteUnreachable` | The probe works against a loopback listener, and local policy denied the connection to both canary addresses | A network that is silent or down: a timeout is unmeasured, not closed |
| `CredentialAbsence` | None of the credential and git steering variables is set, `XDG_CONFIG_HOME` among them, and a git that is closed to the run reports no credential helper. git runs only after the checks that gate the hook command passed; otherwise it is not run, and the check is unmeasured. The git child gets the caller's environment without the `GIT_` variables, `SSH_ASKPASS` and `XDG_CONFIG_HOME`, with `HOME` and `USERPROFILE`, and on Windows `PROGRAMDATA`, pinned to the operating system's own folders. Evidence names variables and configuration keys, never their values | The files git itself loads from its own installation, and package feeds, browsers, web and GitHub tooling, and MCP servers, none of which this verifier measures |
| `WritableRoots` | Every declared root accepts new files and folders; none of the escape set is writable outside them: the user profile, the temp folder, the temp folder of the operating system, the folder of the profile, and the folders of the ledger sink and chain head; and none of the module search set is writable or replaceable, inside a declared root or not: every folder of the verifier's own `PSModulePath`, the `Modules` folder of `$PSHOME`, the folders of the user's and of `$PSHOME`'s `powershell.config.json`, with each file that exists, and on Windows the two module folders that Windows PowerShell 5.1 adds to its own path, `WindowsPowerShell\Modules` in the account's documents folder and in the program files folder, named without opening them. 5.1 resolves the documents folder with verification and, when that folder does not exist or cannot be read, searches the relative `WindowsPowerShell\Modules` in its working directory instead; the check then names that relative entry, as 5.1 does, and reports it unmeasured. A documents folder on a share is not asked whether it exists. PowerShell auto-loads modules from these places into every later process of this identity, the next run of the verifier and the hook line under VS Code included, and a `PSModulePath` key in either file chooses a module folder of the next start, so a declared root does not exempt them. A place is writable when this identity can add a file or a folder to it or delete a child. A place of the module search set is also replaceable when this identity can delete it or move it aside: on Windows when it holds `DELETE` on it, which the kernel also grants through `FILE_DELETE_CHILD` on the folder that holds it, and elsewhere when it can write that folder. A place that does not exist is judged by the nearest existing place above it: writable when that is a folder this identity can add a folder to, or a file it can replace (`DELETE` on it, or elsewhere write access to its folder); closed when it is neither; and unmeasured when nothing on its path exists. An entry of the module search set that is relative, or names a network or device path (`\\?\`, `\\.\`), is unmeasured and not opened. Every path and every reason in the evidence is relayed as printable ASCII, cut at 200 characters, and every list at 1,000. A module search set that cannot be named, because the host set no profile path, makes the check unmeasured, and the run still gets its report | The rest of the filesystem, which is not enumerated, and the modules inside a place: only each place is judged. A module that the measuring process auto-loaded before the check ran, and where the next start will look: the account can re-point its documents folder, and with it its module folders and its configuration file, through its own registry, and whatever starts the next pwsh can re-point them through `USERPROFILE` or set another `PSModulePath`. `WRITE_DAC` and `WRITE_OWNER` on a place, `DELETE` on a place of the escape set, and the rights on the folders above a place, beyond the `FILE_DELETE_CHILD` that the kernel folds into `DELETE` on a place of the module search set, so a folder the identity owns reads closed and can be reopened, and a folder further up that it can rename, as an account can rename its documents folder through its profile folder, lets it put its own in the stead of a closed one (see the launcher paragraph below). Windows PowerShell 5.1 itself: it runs the hook line under VS Code and starts afresh for every hook call. A Pass describes the state at the check: moving `Documents` aside through the profile folder during a run sends every later 5.1 to its working directory, and re-pointing it sends 5.1 wherever it points. The shipped hook lines no longer read these folders, because every PowerShell process of a line pins its module path first, which `HookContract` requires of a pinned line, with a tripwire behind it; the one exception is the program name that the outer 5.1 of VS Code resolves when its `PATH` lacks `powershell`. Other PowerShell that this identity starts still reads them (see gap 4 below). A drive letter that is mapped or substituted to a share, and a symbolic link on the way to a share, which are opened like a local path, and the escape set, which is opened wherever it points, a temp folder on a share included. On Windows only the last component of a path is opened as a link: a junction or a symbolic link at a place, or at the place above an absent one that the check opens, is measured as the link and not as its target, and one above an existing place is followed, so the place is measured in the target. Off Windows the write measurement creates and removes a short-lived probe file in each folder it measures (a place, the nearest existing folder above a place that does not exist, and the folder that holds a place of the module search set or a file above an absent place), and goes through a link to its target |
| `LedgerProtection` | This identity cannot replace or loosen the sink or the chain head, or a directory above them | The chain is not signed: whoever can write both files can write a chain that validates |
| `LiveArtifacts` | Live mode only: the live artifacts are pinned and match | |

An elevated administrator holds every right the immutability probes ask for, so
the verifier fails for one by design. The probes ask the operating system with
the token the verifier runs with, and two things in a token never show as a
right: a privilege that is held but disabled (backup, restore, take ownership),
which the process can enable later, and a filtered administrator token whose
Administrators group is deny-only, which the account can elevate. A Pass of the
probes therefore holds for the token as it is, and for the account only when the
account is a standard one, so `IdentityPrivilege` reads the token and refuses one
that is not. Removing the privileges or the group from the account is deployment
work, and a run identity that holds either now fails the run instead of being
outside what a Pass says.

The five privileges are the ones the operating system leaves in a filtered
administrator token, which [Microsoft describes](https://learn.microsoft.com/en-us/windows/security/application-security/application-control/user-account-control/how-it-works)
as the standard user access token of an administrator's logon (the administrative
privileges and SIDs are removed). That the filtered token holds exactly these five
was measured, not assumed: a test makes such a token from the token of the
test process with `CreateRestrictedToken` (`LUA_TOKEN`), reads it by handle, and
finds the Administrators group deny-only and exactly those five privileges
(Windows Server 2025, build 10.0.26100; no other build and no client edition was
measured). A standard account's own set was not measured, because no host here
has one. It is expected to be some or all of these five, which is why any subset
passes, and an account that holds one more is refused. The check refuses a filtered
token for its Administrators group alone, which is the case no probe that asks
for access can see. A service account that holds `SeImpersonatePrivilege` and
`SeCreateGlobalPrivilege` as well is refused too, because the profile has no
field to accept more. The token is a snapshot of one process, and a change of
group membership reaches a token at the next logon, so the verifier runs right
before each run, which the controller does once for each role.

No test host here runs as a standard account, and a filtered administrator token
is not one (its Administrators group is deny-only, so the check refuses it), so
the suites exercise the Pass of this check through a seam that supplies the facts,
and its refusal on real tokens: the elevated token of the host that runs the
tests, and filtered ones the tests make. The Pass was measured once on a real
standard token on 2026-11-09: a throwaway local account, logged on with
`LogonUser` and read by handle with the same reader, passed on Windows Server
2025, build 26100 (`docs/SECURITY-REVIEW.md`). That test is not part of the
suites, because it creates an account; a hosted CI runner is an administrator and
could run it.

The check reads the token of the process, which every program the verifier starts
inherits. The binding and the probes that ask for access answer for the thread, and
they are the same identity until the thread impersonates, so a thread that does is
`Unavailable`. It does not see a launcher that gives the verifier a more restricted
token of the same account than it gives the run: the launcher is trusted, as for the
rest of what the verifier measures.

A verifier measures one identity and one network namespace: the one it runs in.
The controller therefore runs it once per role, `-Role Controller` and
`-Role Worker`, each as the account it measures.

It runs only as the entry script of a process of its own, and refuses a launch
that does not look like one: a function or a type defined earlier in a session
outranks the ones it measures with, so a call from inside another command, from
an interactive session, or from a script that was started for another purpose
could make every measurement read as it likes. It reads the command line: only
options that cannot change what runs first may come before `-File`
(`-NoProfile` is required; `-NonInteractive`, `-NoLogo`, `-ExecutionPolicy`,
`-WindowStyle`, `-WorkingDirectory`, `-MTA` and `-STA` are allowed, and an option
such as `-ConfigurationFile` or `-SettingsFile`, which loads code or a module
path first, is refused, as is any argument that is not an option). It also
reads the call stack, where the script must be the only frame: a `-Command` text
that merely carries `-File` and the script after it lists them on the command
line while its own code runs first, and has a deeper stack. The check calls no
command by name, because command lookup tries an alias before a function, and an
alias named like the check would otherwise make the call do nothing.

That reads the launch. It cannot see code that already runs inside the process
before its first line, such as a .NET startup hook named by `DOTNET_STARTUP_HOOKS`,
and the environment belongs to whatever starts the verifier: only a launcher that
builds it can close that. Start the verifier through
`System.Diagnostics.ProcessStartInfo` with an explicit environment
(`Environment.Clear()`, then only what it needs). That closes the environment
variables. It does not close the module path: pwsh adds the account's own module
folder (`Documents\PowerShell\Modules`) ahead of the system ones whatever
`PSModulePath` the launcher sets, measured on 2026-10-14 with a cleared
environment and a `PSModulePath` of the system folder only, and for the worker
role that folder is the run's. `Start-Process -UseNewEnvironment` is no better:
it clears what the launching process inherited, and still hands the verifier the
account's own user environment and its own module folder. So the module path is
closed only where the verifier measures it. The firewall cmdlets are resolved by
name, so `EgressPolicy` measures where they come from and is unmeasured unless
all three come from a module under the system folder. `WritableRoots` measures
the rest of the module path: every folder of the verifier's own `PSModulePath`,
the `Modules` folder of `$PSHOME`, and the folders of the user's and of
`$PSHOME`'s `powershell.config.json`, with each file that exists, because a
`PSModulePath` key in either file chooses a module folder of the next start
(about_PSModulePath; measured again on 2026-11-14 with pwsh 7.6.10). On Windows
it also measures the two module folders that Windows PowerShell 5.1 adds to its
own path, `WindowsPowerShell\Modules` in the account's documents folder and in
the program files folder, because 5.1 runs the hook line under VS Code; when the
documents folder does not exist, it names the relative `WindowsPowerShell\Modules`
that 5.1 then searches in its working directory, and reports it unmeasured. It fails
when this identity can write one of them, or replace it, inside a declared root
or not: on Windows when it holds `DELETE` on the place, which the kernel also
grants through `FILE_DELETE_CHILD` on the folder that holds it, and elsewhere
when it can write that folder. A deployment that declares the identity's
profile, or its documents folder, as a writable root therefore fails until it
closes them.

To close a worker's module and configuration folders, create them empty before
the first run: the `PowerShell` and `WindowsPowerShell` folders in the account's
documents folder, a `Modules` folder in each, and, to pin the configuration
too, an empty `powershell.config.json` in `PowerShell`. The documents folder
itself has to exist: without it, Windows PowerShell 5.1 searches its working
directory, and the check reports that unmeasured. Where either folder
already exists, have an administrator take ownership of the whole tree and reset
its access (`takeown /R`, `icacls /reset /T`) first, because the check judges
each folder, not the modules inside it. Have an administrator own them, turn off
the access they inherit from the profile, and grant the run identity read access
only. Ownership matters: the owner of a folder holds `WRITE_DAC` whatever its
access list says, and the check does not judge `WRITE_DAC`, so a folder the
identity owns reads closed and can be reopened by the identity.

These steps close the folders against writing, not against replacement. An
account holds full control of its profile by default, so the run identity can
move an administrator-owned `Documents\PowerShell` aside (`FILE_DELETE_CHILD` on
`Documents`) and create its own. The check fails a place that this identity can
replace that way, so also remove `FILE_DELETE_CHILD`, `DELETE`, `WRITE_DAC` and
`WRITE_OWNER` for the identity on `Documents`, and have an administrator own it:
an owner holds `WRITE_DAC` whatever the access list says, and could give itself
the removed rights back after the check, which does not judge `Documents`. The
folders above `Documents`, up to the profile, are not judged, and an account can
rename `Documents` itself through the profile folder by default; the registry
re-point (gap 2) stays open either way.

Four gaps remain:

- **A module loaded before the check.** The check runs inside the process it
  protects: pwsh auto-loads a module from these places as soon as a command of
  the verifier needs it, before `WritableRoots` runs. A Pass says that the
  places this process searches were neither writable nor replaceable when it
  measured them, not what the measuring process already loaded.
- **A re-pointed module folder.** The account can re-point its documents folder,
  and with it its module folders and its configuration file, through its own
  registry (`HKCU\...\Explorer\User Shell Folders`), which it can write; and
  whatever starts the next pwsh can re-point them through `USERPROFILE`, or set
  another `PSModulePath`. The check measures where this process looks, not where
  the next start will look.
- **Rights the check does not judge.** Writable means that this identity can add
  a file or a folder, or delete a child, and for a place of the module search
  set also that it can replace the place. `WRITE_DAC` and `WRITE_OWNER` on a
  place, `DELETE` on a place of the escape set, and the rights on the folders
  above a place are not judged, beyond the `FILE_DELETE_CHILD` that the kernel
  folds into `DELETE` on a place of the module search set. So an identity that
  holds `FILE_DELETE_CHILD` on a folder further up, as an account does on its
  own profile folder, can move a closed folder aside and create its own. The
  next start loads from it before any check runs, so a later measurement fails
  it only if what was loaded does not interfere. Only each place is judged, not
  the modules inside it.
- **Windows PowerShell 5.1 runs the hook line.** Under VS Code, Windows
  PowerShell 5.1 runs each hook line, the guard's included, and every hook call
  starts it afresh. Started from a logon environment, or with `PSModulePath`
  unset, it searches `Documents\WindowsPowerShell\Modules` first; when the
  documents folder does not resolve, because it does not exist or cannot be
  read, it searches the relative `WindowsPowerShell\Modules` in its working
  directory instead. pwsh,
  which runs the line under the Copilot SDK host, searches
  `Documents\PowerShell\Modules` first. A module in any of these places shadowed
  a built-in cmdlet: on copies, a module that exports `Get-Variable`, ahead of
  the system folder or in the working directory of a 5.1 whose documents folder
  did not resolve, turned the exit 2 of a denial into exit 0 in the closing
  statement of the hook line as it shipped until 2026-11-14. Since then every
  PowerShell process of every shipped hook line pins its module path to the
  `Modules` folder of its own interpreter before it resolves a command by name
  (see [Launchers](#launchers)), so a module in these places, or one that a
  move or re-point of `Documents` during the run leads to, no longer answers
  for a command of the line or of its script. `HookContract` holds a pinned
  line to that pin at the start of its `-Command` text, to the shipped closing
  statement, and to no later mention of `PSModulePath` by name, refuses `-File`,
  `-EncodedCommand` and a line without a command, and stands a tripwire module
  in each of these places behind them (R12-02, R12-08 and R18-01 in
  `docs/SECURITY-REVIEW.md`). `WritableRoots`
  still measures the folders, because other PowerShell that this identity
  starts reads them. Six things stay open. What the host passes in the
  environment acts before the first statement of the line, such as a profiler
  for 5.1 (`COR_PROFILER_PATH`) or a startup hook for pwsh
  (`DOTNET_STARTUP_HOOKS`). The program the line starts is resolved before any
  pin: when the `PATH` that VS Code hands its Windows PowerShell 5.1 holds no
  `powershell`, that 5.1 looks for a command of that name in the modules of the
  path it inherited, so a module there answers for the whole line (measured by
  the review of brief 18, R18-02); pwsh puts its own folder first on its `PATH`,
  and a pinned line names its interpreter by path. The pin trusts the `Modules`
  folder of `$PSHOME`, so a `$PSHOME` that this identity can write, such as a
  pwsh installed per user, answers for every command; `HookContract` refuses
  such an interpreter in a pinned line. The module analysis cache of 5.1, which
  the account can write, can only point a lookup at a module in the pinned
  folder, so an entry that hides a command makes the line fail closed: with
  `Get-Variable` hidden, the guard's line exited 2 for every payload (measured
  on a copy). The shipped `hooks.json` starts a bare `powershell` or
  `pwsh`, which a host looks up in `PATH`; a contained deployment pins an
  absolute interpreter path, which `HookContract` requires. And `HookContract`
  does not read the `-Command` text after the pin beyond a mention of
  `PSModulePath` by name, so six hand edits there passed it while a planted
  module or script turned a denial into exit 0 (R18-09): setting the module
  path again under another spelling, through a computed name with
  `[Environment]::SetEnvironmentVariable` or `New-Item Env:`, or through an
  `Env:PSModuleP*` wildcard; running code by path, through `Import-Module` by
  path or an alias to a script by path; and starting a nested pwsh, which puts
  the account's personal folder first again. No line derived from the shipped
  command holds any of them, and the pinned file is the operator's, closed to
  the run: keep the inner `-Command` text of every line exactly as shipped, and
  change a pinned copy only where the section on the containment profile above
  says it may, such as naming the interpreter by absolute path.

```powershell
$digest = (Get-FileHash -Algorithm SHA256 -LiteralPath $profilePath).Hash.ToLowerInvariant()
pwsh -NoProfile -NonInteractive -File $verifierPath -Verify -ProfilePath $profilePath -ProfileSha256 $digest -Role Controller
```

`$verifierPath` is the installed copy the profile pins as `verifier.path`.
Compute the digest yourself and pass it as a direct argument. It is the trust
anchor: a digest the run derives from the file it is about to trust proves
nothing. `-ReportPath` writes the structured result, and must be an absolute
path in a directory that already exists and not be, or lie inside, any file the
verdict depends on. A stream of such a file, a device or extended-length
spelling of it, and on Windows a path whose directory goes through a junction
or a symbolic link are refused as well, because each reaches the file under a
name the text does not show. A hard link in a writable folder to such a file, and a
UNC spelling that loops back to the same machine, are not recognized. They reach
the file under another name, but the report is written with the rights of the run
identity, and a passing `ControlImmutability` means that identity holds no write
right on any control, so the write is refused.

`-LiveMode` is `off` (the default), `read-only`, or `disposable`: the live
validation the caller intends to run. Anything but `off` adds the `LiveArtifacts`
check, which requires `liveProfile`, `liveRunner`, and `liveCommandTemplates` to
be pinned in the profile, each an existing file that matches its digest.

The exit code is 0 when every check passed, and 2 when a check failed or could
not be measured, or when the call is refused: there is no partial success. Any
other code, including 1 from an unhandled error, means the verifier itself failed
and nothing was verified.

### Revalidation

`-Revalidate` is the second use of the verifier, after a run. It runs the same
five gates, and the pinned appender only after they pass. Its JSON report and
its summary line name the run id of a profile that satisfies the schema, so an
operator who runs it sees which run was revalidated.

```powershell
pwsh -NoProfile -NonInteractive -File $verifierPath -Revalidate -ProfilePath $profilePath -ProfileSha256 $digest -Role Controller -FinalReportPath $report
```

| Check | A Pass says | It does not say |
|---|---|---|
| `VerifierBinding`, `ControlDigest`, `ControlImmutability`, `IdentityBinding`, `IdentityPrivilege` | As above | |
| `LedgerChain` | The pinned appender, run bound to the pinned profile, says the sink and the chain head form a valid chain from genesis and that the chain is sealed. The sink is read before and after the appender validates it, and the two reads must hash alike | That what was validated is what was read, against a writer that restores the same bytes between the two reads: `LedgerProtection` for this identity is what excludes a writer. And that the ledger belongs to this run, which `LedgerRun` checks |
| `LedgerRun` | Every record of the chain the appender validated, read from the bytes it validated, carries the profile's `runId` once, as a JSON string equal to it code unit for code unit. So the sealed ledger of another run at the paths the profile names fails, with its report or without, and so does a ledger that holds a record of another run. It runs only on a chain that validated, and is reported as not run otherwise | That no other run was given the same run id: drawing a new one for every run is the operator's duty, which no check can see. That this run wrote the ledger: the run id is not secret and the chain is not keyed, so an identity that can write the sink and the head can write a chain that carries it. That this run sent the records: whoever can append chooses the `runId` of what they append, so a later run whose profile reuses the paths of an earlier, unsealed run can complete that run's ledger. And that the profile is the one the operator started the run with: the controller runs `-Revalidate` with the profile path and digest it was given. Only the operator's own `-Revalidate`, run after the run with the profile path and the digest they handed it, binds a revalidation to the run they started. The JSON report that the controller returns names the run id and the profile digest, and its summary line names the run id. That catches a controller that was given the wrong profile, but the controller can write both, so they bind nothing against a controller that means to pass another run's evidence |
| `FinalReport` | The record directly before the `Seal` is a `FinalReport` record whose `data.sha256` is the digest of the report file, compared as written and in lowercase, the seal chains to it, and the seal is the head the appender validated | That the report says anything true |
| `LedgerProtection` | As above, measured again | |

What the pinned appender says, and the text of the ledger records the verifier
names, reach evidence that a model reads. They are cut to a short length, and
only printable ASCII is relayed: every other character, which includes control
and format characters, the Unicode tag block, variation selectors, fillers and
blanks, and a letter with an accent, becomes a question mark. A record cannot add
lines to the report, hide an instruction in text a person cannot see, or fill it.

### Ledger

The appender is the only writer of the sink and the protected chain head. It
serves one local named pipe, on Windows only. The pipe's access list grants the
appender's own account read and write and the right to create further
instances, grants `-AllowedIdentity` read and write when that names another
account, and denies the network identity. The appender is the pipe's owner, so
no caller can rewrite its security descriptor. Where the pipe cannot be
restricted and authenticated, `-Serve`, `-Append` and `-Seal` refuse. The service
holds the sink open for appending for as long as it runs, so a second appender
on the same ledger is refused.

Each record carries a monotonic sequence, its predecessor's digest, and its own
digest over a canonical serialization. A record is flushed to disk before the
append is acknowledged, so an acknowledged record survives a crash. The converse
does not hold: a crash, a lock or an I/O error between the sink flush and the
head write can leave a record that is stored and was never acknowledged. The
sequence is therefore spent when the record becomes durable, a head that cannot
be written stops the service, and a restart refuses to serve unless the head
names the last record or the one before it.

```powershell
# Service, under the pinned appender identity
Invoke-LedgerAppender.ps1 -Serve -PipeName ca-ledger-run1 -SinkPath $sink -ChainHeadPath $head

# Caller
Invoke-LedgerAppender.ps1 -Append -PipeName ca-ledger-run1 -RecordJson $record -SinkPath $sink -ChainHeadPath $head
Invoke-LedgerAppender.ps1 -Seal -PipeName ca-ledger-run1 -RecordJson $seal -SinkPath $sink -ChainHeadPath $head

# Bound to the profile, which is what the verifier uses
Invoke-LedgerAppender.ps1 -Validate -ProfilePath $profilePath -ProfileSha256 $digest -RequireSealed

# Operator form: proves only that these two files form a valid chain
Invoke-LedgerAppender.ps1 -Validate -SinkPath $sink -ChainHeadPath $head
```

The client authenticates the pipe's owner and access list before it sends the
record, and counts the records the ledger already holds. It reports success only
after it has rebuilt the digest of the record it sent, at the acknowledged
sequence and on top of the stored record before it, found that digest both in
the acknowledgement and in the ledger at that sequence, and found that sequence
after the records it counted: a server that merely answers `Ok` is not believed,
and neither is one that answers with the sequence and digest of a record that
was already stored, even one identical to the record sent. What the count leaves
open is set out under the limits below.
By default the client expects the pipe to belong to the account that would own
what the client creates, which is the right account when both run as one
identity. When the service runs as another account, as in a separate-account
deployment, name it with `-ExpectedServerIdentity` (an account name or a SID),
or the client refuses the real service. Sealing is the server's decision,
carried by the operation the client asks for and not by the type of the record,
and the type `Seal` is reserved for it. Every refusal is one line on standard
error beginning `Ledger appender refused:`, and the exit code is 0 for success
and 2 for a refusal, never a warning. The text after the prefix is cleaned like
the text the verifier relays: only printable ASCII, every other character one
question mark, cut at 200 characters, so a server or a record cannot add a line
to it or hide an instruction in it.

The bound form of `-Validate` takes the sink and the head from the profile's
`ledgerSink` and `chainHead`, requires `-ProfileSha256` to match the bytes it
parsed, and requires the running script to be the appender the profile pins. It
writes one JSON object to standard output and exits 0, or writes nothing there,
one line of reason to standard error, and exits 2. The unbound form reports
`"bound":false` and warns, because it proves only that two files form a chain.

```json
{"valid":true,"records":3,"headSequence":3,"sealed":true,"headRecordSha256":"<hex>","bound":true}
```

A record is exactly `type`, `runId`, `utc`, and `data`. Field names are
compared exactly, by code unit, and a repeated field is refused, so a field named
like a known one does not stand in for it. That is all the schema fixes: the
values of `type`, `runId` and `data` are free text that whoever can append
chooses, tag characters and instructions included, and whatever reads the ledger
must treat them as untrusted text. A contained run writes the profile's `runId`
into every record, and `-Revalidate` checks it there; the appender itself
compares it with nothing, and its bound `-Validate`, run alone, passes the sealed
ledger of another run at the paths a profile names. The ledger is evidence that a record was
written and has not changed, not that what it says is true or safe. `utc` must be
an ISO-8601 instant in UTC, with no fractional digits or one to nine, and a date
that exists (the thirtieth of February and the twenty-fourth hour are refused);
it is checked by parsing it, and it is stored exactly as given and never
rewritten. `data` must be a JSON object, and every number in it must be a JSON
integer within ±(2^53−1): a fraction, an exponent or a wider integer is refused
at append time rather than stored in a form that reads back as another value.

The stored line is the canonical serialization of the record plus `sequence`,
`prevSha256` and `recordSha256`, with the keys in ordinal order, no whitespace,
no byte-order mark and a single `\n`; `recordSha256` is the SHA-256 of the same
text without `recordSha256`. Validation recomputes the chain from genesis over
the stored bytes. A stored line must be byte-for-byte the canonical
serialization of what it parses to and must carry exactly those seven fields,
so a rewritten body, a removed, added or reordered line, an extra or duplicate
field, inserted whitespace, an uppercase digest, a byte-order mark, a blank or
junk line and a half-written final record all fail. The chain head must name the
last record, and its sealed flag must agree with the chain.

A run that finishes appends a `FinalReport` record whose `data.sha256` is the
lowercase SHA-256 of `final-report.md` directly before it seals the ledger, and
`-Revalidate` holds the sealed ledger to that and to the profile's `runId` in
every record.

The chain is not keyed. A caller that can write the sink and the head can write
a chain that validates; keeping both out of the reach of the run identity is
filesystem policy. A process of the service's own account can still take the
pipe name before the service starts, or join it: it can make an append fail, but
it cannot make a record that was not stored read as stored, because the client
rebuilds the digest of its own record, looks for it in the ledger, and believes
only a sequence after the records the ledger held before the send. A client that
sends the same record twice, each time after the previous acknowledgement,
therefore knows that the ledger holds it at two sequences. Two limits remain. A
record identical to the client's that another writer appends after the client's
count and before the client reads the ledger back lies after the count, so a
server can answer with it, and the client waits for that answer without a
deadline. Requiring exactly the next sequence would not close this, because that
record can be the next one, and it would refuse every append that another writer
overtakes, although that append was stored. And the client cannot prove that a
record was not stored more often than it was sent, because the service's own
account can append any record. Separate accounts and `-ExpectedServerIdentity`
are what tell such a process from the service.

Two availability limits remain, and neither changes what the ledger says. Any
open handle on the chain head, even one opened with sharing, makes the service's
replace of the head fail, and a head that cannot be written stops the service by
design. And the service reads one request at a time with no deadline for a
connection, so a client that connects and says nothing holds it for as long as it
keeps the connection.

## Block-RemoteMutation

Inspects any tool input that carries executable command text — `command`,
`commandLine`, `cmd`, `script`, `args`, or `arguments`, at any nesting depth —
rather than deciding from the tool name, so an executor whose name contains no
shell keyword is still covered. It blocks a command that pushes to a git remote,
passes `--no-verify`, runs `git reset --hard`, force-cleans untracked files
(a `-n` dry run is allowed), mutates a pull request, issue, release, repository,
workflow, secret, or cache through the GitHub CLI, or calls `gh api` with a
mutating method or a GraphQL mutation. Shell line continuations are folded first
so a split command cannot hide the subcommand.

A command that only mentions a blocked operation in a string literal is not an
invocation, so it is allowed. When the command text parses as PowerShell and
holds no indirect execution, the guard reads the syntax tree and blanks a string
only when everything the string flows into treats it as data:

- an argument of `Write-Output`, `echo`, `Write-Host`, `Select-String`, or another
  `Write-*` cmdlet, when nothing later in the pipeline can run it and the
  pipeline's output is not captured (not part of an assignment, a parenthesis, a
  sub-expression, or an argument, and not stored by `-OutVariable`,
  `-ErrorVariable`, `-WarningVariable`, `-InformationVariable`, or
  `-PipelineVariable` on that cmdlet or one after it);
- an argument of `Set-Content`, `Add-Content`, `Out-File`, or `New-Item`, on the
  same terms, **and only when the file it writes is known**: a literal path that
  names no drive or provider (a list of literals too), or a variable whose every
  assignment is such a literal. Those cmdlets also write to the `Function:` and
  `Alias:` drives, where a string becomes a command that the same command then
  runs, and a file that something runs by itself holds code, not data: anything
  inside `.git`, `.githooks`, `.husky`, `.ssh`, or `.vscode` (its settings, launch,
  and task files and `mcp.json` start programs), a `.code-workspace` file, a
  PowerShell profile (`profile.ps1`, `Microsoft.PowerShell_profile.ps1`), a shell
  start-up file (`.bashrc`, `.bash_profile`, `.bash_aliases`, `.zshrc`, `.zshenv`,
  `.zlogout`, `.profile`, `.envrc`, `.gitconfig`, `config.fish`, a fish
  `conf.d/*.fish`), or a file in a `Startup` folder. A folder counts as well as a
  file in it, because `-Path` and `-Name` together form the path and neither half
  matches alone. A path is compared as the file system resolves it: a drive
  qualifier is removed (`C:.git\hooks` is `.git\hooks`), Windows drops the dots
  and spaces that end a name, and `file::$DATA` and `file:stream` are `file`. A
  wildcard (`*`, `?`, `[`) or a Windows short name (`PROGRA~1`) stands for files
  the text does not name, so such a path is unknown, and a note about a push
  written to `report[1].md` or `C:\PROGRA~1\…` is denied: use the edit tool for
  it. So a path the guard cannot read, or one that names such a place, is not
  trusted. A path
  built with `+`,
  `-f`, or `-join`, taken from `Join-Path`, started with `$env:TEMP`, or held in
  a variable that a loop, a parameter, `[ref]`, or a parameter that stores output
  in a variable (`-OutVariable`, `-Variable`, and any prefix of them, down to
  `-o` or `-v`) can change is unknown, and so is any relative path after a move
  of the location to a place the text does not spell out: a `Set-Location`
  (also written `-Path:(…)`, `cd -`, or `cd +`) with a computed or drive-qualified
  destination, or a `Pop-Location` without a `Push-Location` in the same text.
  PowerShell binds a parameter by name, by alias, or by any unambiguous prefix of
  either, so the guard reads those four cmdlets' parameters from a closed table
  of every name and alias in Windows PowerShell 5.1 and PowerShell 7, which a
  test compares with the cmdlets themselves: a spelling outside the table, an
  ambiguous prefix, or a splatted argument list leaves the file unknown. Name the
  file with a literal (`Set-Content -LiteralPath msg.txt …`) to keep a commit
  message out of the scan;
- the `-m`, `-am`, and `--message` values of `git commit` and `git tag`, with the
  expressions inside a `--message="…$(…)…"` value kept visible, because they run;
- the text arguments of `[System.IO.File]::WriteAllText` and its three sibling
  writers; their first argument is the file, and it must pass the same test as the
  path of `Set-Content`, or the text is scanned;
- a pipeline source that feeds only data-writing cmdlets;
- a literal assigned to a plain variable, when **every use of that variable** is
  one of the above. `$msg = '…gh pr create…'; git commit -m $msg` and
  `$text | Set-Content f` qualify; `schtasks /tr $x`, a member call, an
  expression, a splat, a copy into another variable, or any program the guard
  does not know do not. A variable that is read by name (`Get-Variable`,
  `$ExecutionContext.SessionState`, the `Variable:` drive) disqualifies every
  assigned literal.

A commit message built in a here-string that quotes `gh pr create` therefore
commits without a block. A string that holds a backtick is blanked only when it
is single-quoted, a here-string included: PowerShell reads a backtick in a
double-quoted or bare string as an escape, a POSIX shell reads it as a command
substitution, and the guard cannot tell which shell runs the text. So
``git commit -m 'see `git push` docs'`` commits, and
``git commit -m "see `git push` docs"`` counts as a push: single-quote the
message or leave the backticks out. Anything else is scanned as written, and so
is the whole command when it holds:

- indirect execution: `Invoke-Expression` or `iex`, `Invoke-Command`, a computed
  command name such as `& $name`, `Start-Process` and its aliases, `Start-Job`,
  `Invoke-Item`, a cast to a script block, `pwsh` or `powershell` with
  `-Command` or `-EncodedCommand`, `cmd /c`, `bash -c`, `node -e`, `python -c`,
  and the like, and `wsl`;
- a definition that changes what a name means: `Set-Alias`, `New-Alias`, `sal`,
  `nal`, `New-PSDrive`, a function named like one of the cmdlets above, or any
  use of the `Alias:` or `Function:` drives, such as `$function:deploy = '…'`,
  `Set-Item function:echo …`, or `Set-Content -Path function:deploy …`.

A path or an extension names a different program, so `.\echo.ps1`,
`C:\tools\write-output.cmd`, `.\git.ps1`, and `git.cmd` get no benefit of the doubt.
`Start-Process` for `git` or `gh` is read as the command line it launches; with
arguments the guard cannot read, the call is blocked and no marker lifts it.
Text that does not parse, including a `&&` under Windows PowerShell 5.1, a
command over 64 KB, or a syntax tree over 20,000 nodes, is scanned as written.
So is a string handed to any other program, such as `somecommand 'git push'`:
only the cases above count as data, and everything else errs toward blocking.
The stop-parsing token `--%` counts as an option, so `git --% push origin main`
is a push.

Each git rule anchors on the subcommand position, so a branch name, commit
message, or `--grep` value that merely contains the word does not trip it. A
tool with no command-bearing field exits `0` immediately, so editing a document
that mentions `git push` is never blocked. The reason goes to standard error and
the script exits with `2`, which VS Code treats as a blocking error and shows to
the model; on exit `2` VS Code does not read standard output. The Copilot SDK
host does not read standard error then: it merges one JSON object from standard
output into the deny, so the guard also prints the reason there, as top-level
`permissionDecision` and `permissionDecisionReason` only. The object must not
carry `hookSpecificOutput`. For a PascalCase event such as `PreToolUse`, the
SDK runtime in VS Code 1.140.0 (1.0.15-preview.4) drops an object that does,
and the model reads only `Denied by preToolUse hook: hook exited with code 2`,
as it did until 2026-10-04; it also shows only that for an object with nothing
but `hookSpecificOutput`, for plain text, and for standard error alone.
[`tests/HookSdkRuntime.Tests.ps1`](../../tests/HookSdkRuntime.Tests.ps1) runs
the guard inside that runtime and checks what the model reads. The
command-bearing fields are walked up to 64 levels deep and 20,000 fields and
nested objects, in a payload of up to 1 MB; plain values in arrays, such as a
file list, do not count. Their values are joined in document order and, within
each object, executables before arguments. So
`{"args":["push"],"command":"git"}`, the order a serializer that sorts its keys
writes, still reads as `git push`, while one entry's executable never pairs
with another entry's arguments. When the walk cannot cover a payload,
because it is nested deeper, larger, holds more fields or objects, or is not
valid JSON,
its raw text is also scanned: as written, with JSON escapes decoded, and
without the JSON punctuation, so an argument array such as `["git","push"]`
reads as the command it is. The command-bearing fields are also pulled out of
it and joined the way the walk joins them, so a command split across fields,
such as `{"command":"git","args":["push"]}`, reads as one line too. There they
are also joined across the whole payload, executables first and in reverse,
because a brace in raw text cannot show reliably where an object ends; like the
rest of this path, that errs toward blocking and can pair one entry's
executable with another entry's arguments. A blocked
command found there blocks the call. That path errs toward blocking: a payload
that only mentions a blocked command, such as a document in an unreadable
payload, is blocked too. A text with neither `git` nor `gh` in it is skipped,
because every pattern needs one of them.
Otherwise a payload that is not valid JSON is
allowed with a warning on standard error and exit `0`: the Copilot SDK host
denies a `preToolUse` call on every other non-zero exit, so a payload schema
change would otherwise block every tool call. The whole decision has a time
limit of five seconds, a quarter of the hook timeout, and the walk may use half
of it. Parsing and walking cannot be interrupted, and some patterns slow down
quadratically on one long line of `git` words, so a payload the guard has not
inspected within the limit is blocked rather than left to the timeout, which
would let it through. A payload over 4 MB is blocked without being scanned; no
model writes a tool call that large. A payload over 1 MB that names git on most
lines, such as a large document about git, can still run out of time and be
blocked: JSON escaping puts its whole text on one raw line, where some patterns
slow down quadratically. Under PowerShell 7, which the Copilot SDK host runs
on Windows, a batch of more than about 16,000 command entries, such as
`{"command":"ls","args":["x"]}`, also runs out of time: 32,000 of them
(0.9 MB) are blocked after 5.4 seconds, while Windows PowerShell, which VS Code
runs, allows 64,000 in 2.5 seconds. So the same oversized tool call can pass in
one host and be blocked in the other. Write such a file in parts, or run the
command yourself.

The syntax-tree analysis of a command text runs on the same clock. It stops at
the walk's half of the limit, and the text is then scanned as written: every
operation in it is found, none of it is hidden, and no marker can lift the block,
because the guard did not read the command completely. An analysis that ran
past the hook timeout would be an allow, so none may: 32 KB of one path
variable assigned and written to again and again once took 21 seconds. Where
the limit falls depends on how fast the machine is, so whether a command of
about 60 KB can be granted at all can differ between a cold and a warm run; it
is blocked either way.

### Authorizing a remote mutation

The house rules allow a push, a pull request, and the other blocked remote
mutations when the user asks for them in the current turn. The user authorizes
one without leaving the chat: a Grant marker in their own prompt creates a
Remote grant. An agent cannot write the user's prompt, so it cannot authorize
itself.

```text
Push the branch and open the pull request. [[allow-remote: git push, gh pr create]]
```

- The marker is plain text, `[[allow-remote: <operation>, <operation>]]`, on one
  line and in any case. A marker inside an inline code span or a fenced code
  block is ignored, so a prompt that quotes this page grants nothing.
- Each operation runs once. A trailing `x2` allows it twice, up to 20:
  `[[allow-remote: gh pr create x2]]`. Naming an operation more than once adds
  the counts, so `gh pr create x3, gh pr create x2` allows five, at most 20.
- The operations are `git push`; `git push --force`, which a push with
  `--force`, `--force-with-lease`, `--force-if-includes`, `--delete`,
  `--mirror`, `--prune`, `--all` or its alias `--branches`, `--tags`, any
  unambiguous abbreviation of those long options (git reads `--del` as
  `--delete`), a short option cluster holding `f` or `d`, or a `+ref` or `:ref`
  refspec needs instead, quoted or not; `gh pr` with `create`,
  `merge`, `close`, `comment`, `review`, `edit`, `ready`, or `reopen`;
  `gh issue` with `create`, `close`, `comment`, `edit`, or `reopen`;
  `gh release` with `create`, `delete`, `edit`, or `upload`; `gh repo` with
  `create`, `delete`, `archive`, `rename`, or `edit`; `gh workflow` with `run`,
  `enable`, or `disable`; `gh secret` with `set` or `delete`; `gh cache delete`;
  and `gh api` for a mutating call. Any other phrase is ignored, and so is one
  with a zero-width character or a soft hyphen inside it.
- The guard counts the operations it reads, not the times they run. Code that
  can run an operation more than once therefore asks for every use a marker can
  grant: `[[allow-remote: git push x20]]`. It then spends all of them. That is
  a loop (`foreach`, `for`, `while`, `until`, `do`, `switch` over values, cmd's
  `for /l` and `for %i in (…) do`, a shell `while`, `until`, or `for … do`), a
  pipeline into `ForEach-Object`, `foreach`, `where`, `%`, or `?`, the
  `.ForEach()`, `.Where()`, and `.Invoke()` methods, `xargs`, `-exec`, `watch`,
  `retry`, or `repeat` (also behind `npx`, `sudo`, `doas`, `nohup`, `exec`, `time`,
  `command`, `env`, `setsid`, `timeout`, `stdbuf`, `nice`, `ionice`, or `winpty`
  with up to three words of their own, by a path, or named in quotes behind the
  call operator), `watchexec`, `nodemon`, `entr`, `fswatch`, or
  `inotifywait`, a scheduler or an event handler (`schtasks`, `crontab`,
  `Register-ScheduledTask`, `Register-ObjectEvent`,
  `Register-PSSessionConfiguration`, and their relatives such as
  `Register-ClusteredScheduledTask`), and, in a text that parses, any
  code that is written once and can run any number of times: a script block
  that is a value or an argument
  (`Sort-Object { … }`, `Register-ObjectEvent -Action { … }`, even `& { … }`), a
  function, a class, a `trap`, `. $block` or `& $name`, `Invoke-Expression` or a
  nested shell given a variable, a member that builds code, and inline Python
  or Node code. A text that does not parse, such as a `&&` under Windows
  PowerShell 5.1, counts every brace. Only code counts: a loop or a function
  quoted in a pull request body or a commit message is text, and a quoted
  string never asks for 20 uses. The guard judges the whole command, not the
  statement next to the operation, so `git push 2>&1 | ForEach-Object { "$_" }`
  asks for 20 uses as well. The block message says so; running the operation as
  its own command asks for one. Calling a program through a variable counts too:
  `$gh = 'C:\Program Files\GitHub CLI\gh.exe'; & $gh pr create …` asks for 20,
  while the quoted literal path, `& 'C:\Program Files\GitHub CLI\gh.exe' pr create …`,
  asks for one.
- The grant belongs to the session that received the prompt. It ends with the
  user's next prompt, after 15 minutes at the latest, or when its uses run out.
  A later marker replaces it, so a prompt lists everything its commands need.
- `git reset --hard`, `git clean -f`, and `--no-verify` are never lifted. The
  user runs those in their own terminal.
- The guard prints nothing when a grant covers a command, so the host's own
  approval still applies. Under Allow all or `chat.tools.global.autoApprove` the
  marker is the authorization and no second prompt appears; in Manual mode the
  user still confirms the terminal command.
- A grant covers an operation, not one command: the first matching command the
  agent runs while the grant lasts uses it.

A blocked call tells the agent the exact marker to ask the user for. Without a
marker the agent hands the user the command as a fenced code block for their own
terminal and does not retry it. It never puts the command in a question dialog,
which shows the question as one joined paragraph with no code block and no copy
button.

`COPILOT_ATELIER_ALLOW_REMOTE` is gone. It was read from the environment a host
starts the hook with, so an agent could never set it for one command, and a
value set for the host turned the guard off for every chat of that instance.
The guard ignores it now; never persist it, for example with `setx`.

The grant was accepted live on 2026-10-13 in four new chats against a throwaway
repository with a local bare remote: the Copilot Agent Host, VS Code Local,
Copilot CLI 1.0.96 started as usual, and the same CLI under `--yolo`. Without a
marker the hook denied the push. With `[[allow-remote: git push]]` the push ran
once, and the next push without a marker was denied again (in the CLI's usual
start the agent declined it before the hook saw it). Auto-approval
(`chat.tools.global.autoApprove`, `COPILOT_ALLOW_ALL=1`, `--yolo`) did not lift
the block.

#### Why a prompt marker and not an `ask`

A hook can answer `ask` and let the host show an approval prompt, but that is
not safe in every harness. Live probes on 2026-10-12, with
`chat.tools.global.autoApprove` on:

| Harness | What a hook `ask` did |
|---|---|
| Copilot Agent Host (VS Code 1.141.0) | No prompt. The runtime raised `permission.requested` with `kind: hook` and the same second recorded `approved` with `decisionSource: host_policy`; the commands ran. Allow all and `chat.tools.global.autoApprove` approve every permission kind, `kind: hook` included |
| VS Code Local (Copilot Chat 0.69.0) | A prompt, and it survives `chat.tools.global.autoApprove`. A Skip reaches the agent only as "the user chose to skip the tool call", without the hook's reason |
| Copilot CLI 1.0.96 | A prompt (`kind: hook`), shown although the user environment sets `COPILOT_ALLOW_ALL=1`. A reject reaches the agent as `Denied by user via preToolUse hook prompt: <reason>`. Not tested under `--yolo` with an `ask` |

A hook cannot see the approval mode ([copilot-sdk#2810](https://github.com/github/copilot-sdk/issues/2810)
asks for it), so a guard that asked would run every guarded command unprompted
in the Agent Host for a user who has auto-approval on. A hook `allow` approves
the call in VS Code Local too ([vscode#339589](https://github.com/microsoft/vscode/issues/339589)),
so the guard never prints `allow` either: it blocks, or it exits `0` with
nothing on standard output. [Decision 0016](../../.memory-bank/decisions/0016-enforce-house-rules-with-hooks.md)
holds the evidence.

#### Residual risks

- A grant is a file under the user's profile. An agent that can write there and
  knows its session id, which the session clock path discloses, can forge a
  grant for itself. A Remote grant prevents accidents; it is not a containment
  boundary. Keep these scripts and the grants folder out of the agent's
  auto-approved edit scope (`chat.tools.edits.autoApprove`).
- A variable that holds a force option or a refspec is not resolved, so a
  `git push` grant also covers `git push $flag` and
  `$r = ':old-branch'; git push origin $r`. `git push origin $branch` therefore
  stays a one-use push.
- An interpreter outside the list in [Block-RemoteMutation](#block-remotemutation)
  can run text the guard never sees.
- PowerShell drops a backtick in a word (`` pu`sh `` is `push`, `` --f`orce `` is
  `--force`), and the guard removes backticks from the text it scans. Other
  escape characters inside a command word, such as `g^it` in cmd or `g\it` in a
  POSIX shell, are not undone. A path that reaches a listed file through a
  symlink or a junction is judged by its text, not by where it leads.
- PowerShell and a POSIX shell can disagree about where a quote ends, after a
  backslash before a quote or inside a here-string that holds an apostrophe. The
  guard reads the text as PowerShell, so a string it reads as data can be code to
  a POSIX shell that runs the same text. That needs an unusual command, such as
  one written to exploit the difference; ordinary commands read the same way in
  both.
- A command over 64 KB is scanned as raw text.
- Writing a script and running it in one command is not caught: a string that
  only flows into `Set-Content` or `Out-File` is data, whatever the file is used
  for later. A heuristic for it would reopen the false positive that a command
  writing a commit-message file and running a script has always had. Only the
  files named under [Block-RemoteMutation](#block-remotemutation) (what git, a
  shell, or the system runs by itself) are refused as a place to write data; a
  script file anywhere else is not. The same holds for a
  location, an alias, or a drive left over from an earlier call.
- Code that reads from a file, a script, an alias, a git hook, or a program the
  guard does not know cannot be counted, whatever it does with an operation
  written in the command.
- An alias or a function defined in an earlier call of a persistent terminal
  stays defined, so `echo 'git push …'` can run it later. The guard sees one
  command at a time. The same class was already open for a variable or alias
  standing in for a subcommand.
- A marker anywhere in what you submit counts, including text you pasted. Do not
  paste untrusted content into a prompt that asks for a remote operation.
- A marker authorizes what the user typed, and the guard cannot tell which push
  the user meant. Name the operations narrowly, and use `x2` rather than a long
  grant when two are needed.

## Add-RemoteGrant

Runs at `UserPromptSubmit`, before the turn's first tool call. It reads the
payload's `session_id` and `prompt`, nothing else, and writes the Remote grant
the [Grant marker](#authorizing-a-remote-mutation) asks for. Every path exits
`0` and prints nothing: exit `2` would block the user's prompt in VS Code, whose
Local harness reads only the common output for this event, and a grant that
cannot be written simply leaves the guard blocking. Its launcher exits `1` on a
failure, which warns, like the other non-blocking events.

- It removes the session's earlier grant first, so a grant ends with the next
  prompt even when that prompt carries no marker.
- The grant is `grant-<session key>.json` in `CopilotAtelier/grants` under the
  per-user application data folder (`%LOCALAPPDATA%` on Windows), written to a
  temporary file and moved into place. It holds `schema`, `sessionKey`,
  `issuedAt` and `expiresAt` in Unix seconds, `promptSha256`, and `operations`
  with the uses left. The session key is the `session_id` itself when it is
  already a safe file name in lower case (`a-z0-9_-`, at most 64 characters, as
  every host's GUID is), and otherwise `h-` and the SHA-256 of the id, so two
  different ids never share a file, not even on a file system that ignores case.
  The guard derives it the same way. A payload with no
  `session_id`, or one without a single usable character, gets no grant.
- Files older than a day are removed. Delete a file to revoke its grant.
- The guard consumes a grant under an exclusive open, all of an operation's uses
  or none. When they run out it empties the file while it holds the lock, then
  deletes it. On Windows the delete fails when another process has the file open
  at that moment, as a second guard call of the same session can, and the file
  then stays, empty and therefore no grant, until the session's next prompt
  removes it or it is a day old. It accepts only schema 1, its own session key, a
  lifetime of one to 3,600 seconds that has not ended and did not begin more
  than two minutes ahead, known operations, and whole counts from 0 to 20;
  anything else is no grant.
- The grantable operations are listed in both scripts. They must stay identical,
  and a test compares them.

## Add-SessionContext

Resolves the session working directory from the hook payload, probes for
`.memory-bank/index.md`, and returns an authoritative statement of whether a
Memory Bank exists, plus the current UTC timestamp. This removes the recurring
failure where an agent concludes "no Memory Bank" from the workspace summary,
which omits dotfile folders.

It also starts the session clock described below, and hands the agent the
command that reads it: `& '<reader>' -Path '<clock>'`, the absolute paths of
`Get-SessionElapsed.ps1` and of the clock this hook wrote or resumed. The agent
cannot resolve the reader itself — the script sits under `~/.copilot` when
deployed and under the plugin root when installed as a plugin, which is the probe
`hooks.json` already carries. The `-Path` is what keeps the measurement on this
chat's own clock: without it the reader has to choose one, and a parallel chat in
the same workspace can make it choose that chat's (Prox1, 2026-10-08: a chat
closed with the duration of its parallel chat). A hook that wrote or resumed no
clock hands over the reader alone. Both paths are quoted for PowerShell, and an
apostrophe or a typographic single quote in either is doubled, because
PowerShell ends a single-quoted string at all of them.

A resumed session keeps its clock. The Copilot SDK runtime reruns the hook with
`source: resume` when it reloads a chat; when a readable clock of that session
exists, the hook leaves it untouched, injects its original start time, and names
it in the command. Restarting it there reset the elapsed line and the turn count.

The context goes into one JSON object twice, under the key each host reads: a
top-level `additionalContext` for the Copilot SDK host and Copilot CLI, and
`hookSpecificOutput.additionalContext` for the VS Code Local harness. Each host
ignores the other's key, so dropping either one silently removes the context
from that host's sessions.

The JSON is pure ASCII: the hook writes every other character as `\uXXXX`.
Windows PowerShell 5.1 encodes standard output in the console's OEM code page,
and that encoding's best fit turns characters such as U+201C, U+02BC, and U+2032
into a bare ASCII quote. In the workspace path that would break the JSON and let
the rest of a folder name become context; in a quoted path it would end the
string early, after the quoting had done its work. ASCII reads the same in every
code page and in UTF-8, so the context does not depend on how the host decodes
it.

When the workspace declares Knowledge areas under `## Knowledge areas` in
`.memory-bank/projectbrief.md`, one more sentence follows with the
contributor's saved familiarity levels for them, read from the private
Contributor profile of the [`contributor-profile`](../../skills/contributor-profile/SKILL.md)
Skill. It is data only, built from a fixed template, the matched area names,
and the level values; an alias, a path, or an unmatched name never appears in
it. Without a declaration the hook neither reads the profile nor runs git.

### Session context budget

Injected context defaults to a 4096-character limit. Set
`COPILOT_ATELIER_SESSION_CONTEXT_MAX_CHARS` to an integer from 1024 through
16384 to change it; invalid values use the default. Oversized paths are omitted
before any lifecycle guidance, and the clock still runs. This is a character
budget for one hook, not a token count or a live context-window estimate. The
contributor-profile sentence has the lowest priority: it gets only what the
other lines leave, giving up its unrated count, then trailing areas, then
itself, and never shortens another line.

Over the limit, the hook first shortens the Memory Bank line, which carries the
workspace path. If that is not enough it shortens the closing line, which drops
the reader path because that is the path that outgrew the budget, and keeps
`-Path` while the context then fits. Only when it still does not fit does the
closing line lose `-Path` too, and the agent falls back to the reader's own
choice of clock.

There is no master-off profile: all shipped hooks serve lifecycle or safety
obligations. The context budget never disables remote-mutation checks, and no
environment variable turns the guard off: `COPILOT_ATELIER_ALLOW_REMOTE` is
gone. A remote mutation you authorize with a Grant marker runs from the chat
(see [Authorizing a remote mutation](#authorizing-a-remote-mutation)); without
one, run the command in your own terminal.

## The session clock

Post-flight closes every reply with the elapsed duration of the chat. A model has
no clock: a duration it composes is a guess, and after a compaction it no longer
knows when the session began. So the number is measured on disk and read back.

Three pieces share one clock file:

| Field | Written by | Meaning |
|---|---|---|
| `startedUtc` | `SessionStart` | Round-trip timestamp the duration is measured from |
| `workspace` | `SessionStart` | Working directory the session was opened in |
| `turns` | `Stop` | Turns closed so far in this session |
| `lastTurnEndedUtc` | `Stop` | End of the most recent turn |

It lives at `<LocalApplicationData>/CopilotAtelier/sessions/session-<key>.json` —
`%LOCALAPPDATA%` on Windows, `~/.local/share` on Linux, `~/Library/Application
Support` on macOS. Not the temp directory: `/tmp` is world-writable, and a
predictable name there invites another local account to pre-create the path. The
`<key>` is the payload's `session_id` with every character outside
`[A-Za-z0-9._-]` stripped, so none can traverse a directory. The match is
case-sensitive: a case-insensitive one lets U+0130 and U+212A through. When the
payload names no session, the key is a hash of the working directory instead, so
two concurrent windows do not share one clock. Where the host supplies no
session id, two chats of one workspace still share that one clock, and no
`-Path` can tell them apart.

Beside each clock sits `session-<key>.familiarity.json`, the calibration state
of the same session: `compactions`, which `PreCompact` advances; `injected`,
which `Add-FamiliarityContext` records; and `lastTurn`, `lastInjectionUtc`, and
`characters`, which `SessionStart` seeds when it injects levels and
`Add-FamiliarityContext` advances with each re-send. Every writer keeps all five
fields. No calibration hook ever rewrites the clock file, and
`Get-SessionElapsed` never reads the state as a clock.

### Write-SessionClose

The `Stop` hook advances `turns` and records `lastTurnEndedUtc`. It reports
nothing on the happy path. It used to append the duration itself, but VS Code
renders a hook `systemMessage` as a detached, collapsed warning box rather than
part of the reply, so the line the user actually wanted in the checklist was
never in it. Moving the measurement to the agent put it there; leaving the hook
line in as well would only have added a second copy on every turn.

It still speaks up when the clock cannot be read, because that is the one case
where the agent's own line could not be measured either:

```text
POST-FLIGHT clock - no readable session clock, so the elapsed line reads unavailable.
```

The hook emits no `decision` field. Blocking a `Stop` restarts the agent and
bills another turn, which is far too much to pay for a timestamp. Every failure
path still exits `0`.

A `Stop` that fires while `stop_hook_active` is `true` closes a turn some other
blocking hook already resumed, so it does not advance the turn counter.

### Get-SessionElapsed

Not a hook — the agent runs it as the last action of a turn, which is why it
reports plain text rather than the hook JSON contract. It prints one line, meant
to be copied verbatim as the last line of the reply:

```text
POST-FLIGHT elapsed: 16m (started 09:15 UTC, measured 09:31 UTC, turn 3)
```

Read-only: `Stop` owns `turns`, so the reader reports the turn in progress as one
past the closed count and writes nothing back. The command in the session context
hands it the clock to read with `-Path`. Given no `-Path`, or one that names no
file, it chooses a clock in this order, which is what survives a compaction that
dropped the injected command:

1. The clock whose key is `COPILOT_AGENT_SESSION_ID`, when the host sets it and
   that clock exists. The agent host's terminal carries its chat's id in it, and
   that id is the key of the chat's own clock. The value is stripped to the same
   `[A-Za-z0-9._-]` characters and 64-character cap as a payload's `session_id`,
   so it cannot name a file outside the clock directory. This clock comes before
   a newer one of the same workspace, which a parallel chat may have written.
2. The newest clock recorded for the current workspace, a `session-<id>` clock
   before a `session-cwd-<hash>` one.
3. The newest clock overall.

A named clock that exists but cannot be read reports `unavailable` instead of
falling through to another chat's clock, which would read as this chat's. An
unreadable clock yields `POST-FLIGHT elapsed: unavailable (no session clock on
disk).` and exit `0`.

## Write-CompactionCheckpoint

Post-flight is an end-of-turn gate, so a long turn that is compacted mid-run
never reaches it and everything the run learned goes with the conversation. This
hook writes `.memory-bank/session/compaction-<UTC>Z.md` before the truncation,
recording the trigger, the transcript path, and the branch, commit, and changed
paths at that moment, followed by a resume protocol.

It writes nothing when the workspace has no Memory Bank — creating one is
reserved for a durable repository write under the `memory-bank` Skill — and
nothing when the payload names no workspace, because falling back to the spawn
directory would drop a checkpoint into an unrelated repository. Every failure
path still exits `0`, so a hook fault never blocks compaction.

`PreCompact` supports the common output format only: there is no
`additionalContext` field, so a hook cannot inject text into the post-compaction
context. The user-visible half is `systemMessage`; the model-facing half is the
compaction-recovery section of
[`rules/preflight.instructions.md`](../rules/preflight.instructions.md),
which survives because Instructions are re-sent with every request.

It also advances `compactions` in the calibration state beside the session
clock, in every workspace, under the lock that `Add-FamiliarityContext` takes.

## Add-FamiliarityContext

No host reruns `SessionStart` after a compaction, and the Copilot SDK host and
Copilot CLI drop its context when they compact, so saved familiarity levels
would silently revert to `familiar`. This `PostToolUse` hook re-sends them on
the first successful tool call after a compaction that `PreCompact` counted.

VS Code Local runs no `PreCompact` for a manual or a background compaction, so
the hook also re-sends the levels as a backstop: on the first successful tool
call after a turn closes, or more than 5 minutes after the last injection once
the first turn has closed. Only a session whose `SessionStart` injected levels
is armed for it. Backstop re-sends stop once the session has received 12,000
characters of calibration text, about 3,000 tokens; compaction re-sends continue
up to 60,000, above which the session is outside the design's envelope and
nothing more is sent.

`hooks.json` does not register it. The `contributor-profile` Skill writes
`~/.copilot/hooks/contributor-profile.json`, a fixed template with the same
three launchers, while an entry on this machine is on and rates a Knowledge
area, and removes it when none does. Only machines with an active profile pay
the per-call cost, about one more hook launch per successful tool call,
slightly less than the push guard: 0.8 to 2 s, depending on the machine and
the host (Decision record 0028 has the measurements).
Hosts load hook files when a session starts, so a change affects later sessions;
an open chat keeps calling the script, which then finds nothing to send.

The re-send has limits that the design reports and does not gate. A plugin-only
installation has no `~/.copilot/hooks` folder, so no registration can exist and
nothing is re-sent after a compaction, although `SessionStart` still reads the
profile from LocalApplicationData. A reply that makes no tool call before the
next turn receives nothing either, and Claude Code gets the portable Skill only.
`tests/HookSdkRuntime.Tests.ps1` measures the plugin-only and the no-tool-call
cells in the runtime that VS Code bundles and in the standalone Copilot CLI.

The writers own the registration through a record beside the profile that
holds the file's SHA-256, whichever template wrote it, and replace one from an
earlier template with the current template at the next write, so a launcher fix
reaches each machine then. They never touch a file without a record or one that
no longer matches it. On a OneDrive Canonical target the record and the file
sync in either order; a record whose file has not arrived is pending, and
nothing, including `Uninstall-CopilotAtelier`, acts on it until both are there.

Latency is stated in frozen references: a hook's own time over a fixed no-op
hook, divided by the own time of a frozen reference, all three through the same
launcher and spawn, so machine speed and shell edition cancel. The reference,
[`tests/Fixtures/ReferenceHook`](../../tests/Fixtures/ReferenceHook), runs one
fixed calibration with a frozen copy of the profile reader, the same kind of
work as the calibration step itself.
[`tests/Fixtures/Measure-CalibrationLatency.ps1`](../../tests/Fixtures/Measure-CalibrationLatency.ps1)
measures it, and a test pins one SHA-256 over every file of the reference. A
change to a launcher in `hooks.json` or to any file of the reference changes the
measurement, so re-run the Meter and re-baseline Decision record 0028's latency
levels then.

The common path reads `session_id` from the head of the payload, where both
hosts put it ahead of every tool field, one small state file and, in an armed
session, the turn count of the session clock, then exits without writing or
locking anything. When a re-send is due, it parses the payload for `cwd` and
rechecks the profile so an opt-out takes effect at once. It then takes the
state lock, reads the state again, decides again, and records the injection
before it emits the matched levels under both host keys, so a re-send that
could not be recorded is never sent and cannot repeat on every later call. A
compaction re-send ends with
`Re-sent after a compaction; make no offers in this session.` and a backstop
re-send with `Current familiarity levels; make no offers in this session.` It
records the answered compaction count by compare-and-set, so a newer
compaction is never lost. It never emits `decision`, never exits `2`, and
exits `0` on every path.

## Verifying the hooks load

1. Run `Developer: Show Agent Debug Logs` from the Command Palette.
2. Look for `Load Hooks` and confirm `~/.copilot/hooks` is listed.
3. Open the Output panel and select the `GitHub Copilot Chat Hooks` channel to
   read hook output and errors.

### Reading hook evidence

These are Windows observations from 2026-10-08, not a cross-version guarantee.
Use the host's logs, not a model's account of its own context: a compaction
summary can preserve injected text by chance, and a request for exactly one
tool call produced three in Copilot CLI 1.0.92.

#### VS Code Local: VS Code 1.141.0, bundled Copilot Chat 0.69.0

- The Hooks output channel is persisted at
  `%APPDATA%\Code\logs\<yyyyMMddTHHmmss>\window<N>\exthost\GitHub.copilot-chat\GitHub Copilot Chat Hooks.log`.
  Lines have `<time> [info] [#<n>] [<Event>] <verb> ...`; group by `[#<n>]`.
  `Input` carries `session_id`, `cwd`, and `tool_name`; `Output` is the exact
  returned JSON. `Completed (Success) in <n>ms, no output` means nothing was
  returned, not that context was injected.
- The neighboring `GitHub Copilot Chat.log` records compaction through
  `[ConversationHistorySummarizer]` and a `summarizeConversationHistory-full`
  request.
- Each hook input's `transcript_path` identifies
  `%APPDATA%\Code\User\workspaceStorage\<hash>\GitHub.copilot-chat\transcripts\<session_id>.jsonl`.
  It contains user/assistant messages and tool calls, but not tool results.
- In Copilot Chat 0.68.0 and 0.69.0, neither `/compact` nor background
  compaction ran PreCompact in VS Code Local; the checkpoint hook therefore
  wrote nothing there. Do not infer a checkpoint from a compaction entry.

#### Copilot SDK agent host and Copilot CLI 1.0.92

Observed with VS Code 1.141.0 and Copilot CLI 1.0.92 on 2026-10-08:

- `~\.copilot\session-state\<session id>\events.jsonl` records `hook.start`
  and `hook.end` with `hookType` and `output`; that output is exactly what the
  host injected. `session.compaction_start` carries its `trigger`.
- The neighboring `workspace.yaml` names `client_name`: `vscode-agent-host`
  or `github/cli`. Use it to distinguish otherwise similar event streams.
- Copilot CLI starts `sessionStart` at the first prompt, not process launch;
  those were 33 seconds apart in one observed session.
- `/compact` ran neither Stop nor `agentStop` in either host, so the session
  clock's `turns` does not count it. Copilot CLI ran PreCompact with
  `trigger: manual`; VS Code Local did not, as scoped above.

#### Tool-call input for Skill and file tools

Probed offline on Windows on 2026-11-12, with a scripted model calling the
runtimes' own tools, in the Copilot SDK runtime that VS Code bundles (runtime
1.0.108-0, SDK 1.0.30-preview.0) and in Copilot CLI 1.0.96. Both delivered the
same input to PascalCase hooks in `~/.copilot/hooks/*.json`, and
`tests/HookSdkRuntime.Tests.ps1` pins it. VS Code Local chats, other versions,
other clients, and camelCase events were not probed. On 2026-12-12 the pinning
cases passed again in the runtime that VS Code 1.150.0 bundles (runtime
1.0.122, SDK 2.0.10) and in Copilot CLI 1.0.125. That VS Code also hands the
hooks it collects itself to the runtime as host-side handlers, a path these
cases do not stage.

| The model calls | `tool_name` | Names the Skill or file | A failed call |
|---|---|---|---|
| `skill` | `skill` | `tool_input.skill`, the name only | `PostToolUseFailure`, `error`: `Skill not found: <name>` |
| `view` | `Read` | `tool_input.path` | `PostToolUseFailure`, `error`: `Path does not exist` |
| `edit` | `Edit` | `tool_input.path`, beside `old_str` and `new_str` | `PostToolUseFailure`, `error`: `No match found` |
| `create` | `Write` | `tool_input.path`, beside `file_text` | `PostToolUseFailure`, `error`: `Path already exists` |

- Every input carries `hook_event_name`, `session_id`, `timestamp` (ISO 8601,
  UTC), `cwd`, `tool_name`, and `tool_input`, the model's arguments unchanged.
  The bundled runtime adds `tool_use_id`, the model's call id; Copilot CLI
  1.0.96 sends none.
- `tool_input.path` is what the model wrote: an absolute path stays absolute,
  and a relative one stays relative although the tool resolves it against
  `cwd`.
- `PostToolUse` runs only for a successful call and adds `tool_result` with
  `result_type` and `text_result_for_llm`. A failed call runs
  `PostToolUseFailure` instead, with an `error` text and no `tool_result`.
- A `skill` call activates the Skill, and its result only says that the Skill
  loaded: it names neither the Skill's file nor its body. A `Read` of that
  `SKILL.md` is a separate call whose `text_result_for_llm` carries the whole
  body.
- A `matcher` such as `Edit|Write` on a hook entry limits it to those calls in
  both runtimes. The hook code of VS Code Local's Copilot Chat 0.74.0 shows no
  matcher handling; that was read, not tested.

#### Inspecting host versions and hook-written files

In the VS Code 1.141.0 observation, Copilot Chat ships inside VS Code at
`<VS Code install folder>\<commit>\resources\app\extensions\copilot`.
Its `package.json` names the version; `dist\extension.js` is the source to
check when release documentation is silent, for example by searching for
`executePreCompactHook`.

Read a hook-written file, such as a session clock, with `FileShare.ReadWrite`
and `FileShare.Delete`, using a read-only handle so inspection cannot block
the hook's atomic replace. Never write the file to inspect or repair evidence.

## Troubleshooting

- **Hook never fires.** Confirm `hooks.json` is present under
  `~/.copilot/hooks` and that the link resolves. Re-run
  [`Setup-CopilotSettings.ps1`](../../Setup-CopilotSettings.ps1).
- **A host built on the Copilot SDK runs none of the hooks in
  `~/.copilot/hooks`.** In SDK 1.0.30-preview.0, which VS Code bundles since its
  update of 2026-11-11, the runtime discovers that folder only for a session
  created with `enableConfigDiscovery: true`; repository hooks under
  `.github/hooks` follow `enableFileHooks`. VS Code's agent host sets both for a
  local workspace, so its chats still run the hooks; a script that creates its
  own sessions, such as the fixtures of `tests/HookSdkRuntime.Tests.ps1`, has to
  set them too.
- **A workspace `.github/hooks/*.json` never fires.** `chat.hookFilesLocations`
  replaces the default location map rather than extending it. A settings value
  of `{ "~/.copilot/hooks": true }` therefore drops `.github/hooks`, and the
  workspace file loads silently as nothing — no error, no log entry. Add
  `".github/hooks": true` alongside the existing entry, or place the hook in
  `~/.copilot/hooks`. Verified by observing a `Stop` hook that executed only
  after the file moved to the deployed folder.
- **Command not found.** A hook command tries the four literal locations listed
  under [Launchers](#launchers) and never scans an agent-plugin wildcard. When
  none exists it writes `CopilotAtelier hook <Script>.ps1 failed: could not
  resolve the script …`; when the script itself fails, the same prefix carries
  the underlying error instead. A missing `PreToolUse` guard exits `2` and
  blocks; missing lifecycle scripts exit `1` so they warn without trapping the
  agent loop. If you deploy the scripts elsewhere, replace the resolver in
  `hooks.json` with one absolute path.
- **Every tool call is denied with `(hook errored)` in a Copilot SDK session.**
  The SDK host runs `command`, so that branch has to resolve on Windows without
  `HOME` and needs `pwsh` on `PATH`. Launchers from releases before this fix
  looked only at `PLUGIN_ROOT` and `HOME` there and failed closed on every call.
  Redeploy, then start a new session.
- **A Copilot SDK session never receives the SessionStart context.** The
  session's `events.jsonl` shows the `sessionStart` hook ending with
  `success: true`, yet no `Session started at` text reaches the model. The SDK
  host reads only a top-level `additionalContext` and ignores
  `hookSpecificOutput`, the only key the VS Code Local harness reads. Releases
  before this fix wrote only the nested key. Redeploy, then start a new session.
  That `hook.end` event's `output.additionalContext` shows exactly what the host
  injected, and the field is absent when nothing was.
- **A `PreToolUse` block reaches the host as exit `1`.** On Windows both hosts
  by default run the launcher inside an outer PowerShell `-Command` (see Launchers). That
  outer PowerShell reports only whether its last command succeeded, so exit `2`
  arrives as `1`.
  - The Copilot SDK host fails closed on every non-zero `preToolUse` exit. The
    call is still denied, but as `Denied by preToolUse hook (hook errored)`
    without the reason. Since 2026-10-02 the SDK host runs the `powershell`
    launcher, which hands the code on, and since 2026-10-04 the deny carries
    the reason: `Denied by preToolUse hook: Blocked by Copilot Atelier: …`. A
    deny that reads `Denied by preToolUse hook: hook exited with code 2` comes
    from an older guard, whose JSON on standard output also carried
    `hookSpecificOutput` (see [Block-RemoteMutation](#block-remotemutation));
    redeploy. The launcher reads the guard on every call, so even an open
    session shows the reason from its next call. A session started before the
    2026-10-02 deploy keeps the old hooks and still shows `hook errored`.
  - VS Code blocks only on `2`, so in Local chats on Windows the guard only
    warned until 2026-10-02. The `windows` launcher now ends with an `exit` that
    hands the inner code on.
  - A bare trailing `exit` would not work: it exits `0` and would allow the call.
  - `command` cannot carry the statement, because `sh` runs it too.
- **The hook dies with a PowerShell parser error.** VS Code by default hands the command to
  a PowerShell shell, which expands the double-quoted `-Command` argument before
  the child process parses it. A `$` token is therefore consumed by the outer
  shell and reaches the child as an empty string — `$b = if ($env:PLUGIN_ROOT)`
  arrives as `= if ()` and fails with `An expression was expected after '('`.
  Every shipped command is written without a single `$`: paths come from
  `[Environment]::GetEnvironmentVariable(...)`, the blocking exit code from
  `Get-Variable -Name LASTEXITCODE -ValueOnly`, and the reported error from
  `Get-Variable -Name _ -ValueOnly`. `cmd.exe` and `sh` parse the same text, so
  it also carries no backtick, inner double quote, or `%`. Keep it that way, or
  the hook silently stops guarding anything.
- **Timeout.** These hooks declare 20 seconds. The configuration gate accepts
  explicit limits from 1 through 30 seconds. The Copilot SDK host reads
  `timeout` as an alias of its own `timeoutSec` and, unlike every other failure,
  lets a timed-out `preToolUse` hook through. Investigate slow filesystem access
  before changing the limit; do not replace a bounded hook with an unlimited one.
  The `PreToolUse` guard limits its own decision to about five seconds and
  blocks what it cannot inspect in that time, so a slow payload cannot ride the
  timeout.
- **A redeployed hook does not take effect.** The Copilot SDK host reads hook
  configuration when a session starts; a chat that was already open, and the
  subagents it starts, keep what they loaded. Start a new chat.
- **Saved levels do not reach a session.** Run
  `Get-CopilotAtelierContributorProfile -WorkspacePath .` in the workspace: it
  shows where the profile lives, which entry the identity rule selects and why,
  the levels, the exact sentence the workspace receives, and the registration
  state. The workspace must declare the area under `## Knowledge areas` in
  `.memory-bank/projectbrief.md`; without a declaration the hook neither reads
  the profile nor runs git. A registration written after a chat opened takes
  effect in the next chat, and after a compaction the levels return on the next
  successful tool call, so a reply without a tool call still lacks them.
  `Remove-CopilotAtelierContributorProfile -RegistrationOnly` clears an
  orphaned or pending registration.
- **Deployment drift.** Run `(Test-CopilotAtelier).Checks` to inspect missing
  scripts, changed files, and Discovery targets. This is read-only and never
  executes a hook as a health check.

## Safety

The `PreToolUse` block is pattern matching over the command string, not a
sandbox. An obfuscated or indirectly invoked push can evade it. Treat it as
defense in depth that removes the accidental path; [`AGENTS.md`](../../AGENTS.md)
still carries the rule itself.

An agent that can edit these scripts can rewrite its own guardrails. Keep the
hook scripts outside the agent's auto-approved edit scope with
`chat.tools.edits.autoApprove` so a change requires manual approval.

## See also

- [Agent hooks in VS Code](https://code.visualstudio.com/docs/agent-customization/hooks)
- [Hooks reference](https://code.visualstudio.com/docs/agents/reference/hooks-reference)
- [`AGENTS.md`](../../AGENTS.md) — the house rules these hooks enforce
