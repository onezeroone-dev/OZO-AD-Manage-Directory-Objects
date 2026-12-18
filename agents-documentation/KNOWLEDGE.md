# Knowledge

Labels: **Verified** (observed or tested, with evidence) · **Inferred**
(reasoned, not tested) · **Hypothesis** (to be tested)

## Environment and commands

- **Unit tests** (no domain or RSAT needed, unelevated), from the repo root:
  `pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1` and
  `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1`.
  They read the comment-based help, so a help edit needs a test run.
- **Unit tests, 1.0.1** (2026-12-16): 222 passed, 9 skipped (ImportExcel not installed) on 7.6 and 5.1, Pester 6.2.0; 231 with ImportExcel 7.8.10 first on PSModulePath (scratch copy) on both. **Verified**. **Needs the development copies of OZO and OZOStrings** beside this repo (`..\OZO-PowerShell-Module`, `..\OZOStrings-PowerShell-Module`, on `development`) or in `$env:OZO_DEV_MODULE_ROOT`: `Initialize-OZOTest` appends `Test-OZOProcessScript` and `ConvertTo-OZOExcelLiteral` from them to the fake modules and throws if a copy is missing or older than `#Requires`. The `#Requires` child tests skip only when a copy meeting the minimum sits in a folder the child really searches (it asks the child; 5.1 adds `C:\Program Files\WindowsPowerShell\Modules`, which here holds OZO 1.9.1 and OZOStrings 1.4.0, so they run). The fake `Export-Excel` records cells as ImportExcel 7.8.10 writes them, plus `Literals` per sheet. **Keep `GetValue` a class method:** `Get-OZOPropertyValue -InputObject $adUser` puts the password in the parameter binding (module logging); the password trace tests fail with it. **Verified**.
- The script needs the ActiveDirectory and GroupPolicy modules (RSAT) and
  a live domain to run for real. Real runs belong in the OZO AD Lab
  (`~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`). **Inferred** from the
  code and README.

## Architecture and key facts

- One class per object type (`OZOADOU`, `OZOADComputer`, `OZOADContact`,
  `OZOADGroup`, `OZOADGPO`, `OZOADUser`). Each constructor does the AD
  work and records `Success` and `Messages`. `OZOMain` loads the JSON,
  creates the objects in that order, moves the default `CN=Users` objects to
  `ADDefaultObjectsOUs`, and writes an Excel report. **Verified** by reading
  the code, 2026-12-03.
- Objects that already exist are skipped, not updated. **Verified** by
  reading the code.
- The unit tests run the real script file in a child process against fake
  modules on TestDrive; an AST test allows only fakes and harmless
  built-ins. **Verified** 2026-12-09.
- The OZO AD Lab installs the latest Gallery release during its DC build
  and uses `OZO-AD-Lab/Builds/Server/OZO AD Lab/ozo-ad-lab-configuration.json`,
  which also holds keys for `ozo-ad-manage-delegations`. **Verified**
  2026-12-03 by reading the OZO-AD-Lab repo.

## Pitfalls and fixes

- **Lab users' passwords expire 42 days after the build.** The lab domain's
  `MaxPasswordAge` is 42 days and the lab was built on 2026-09-28. On
  2026-12-03 every domain user except gkaplan had `PasswordExpired` True
  (21 accounts). An interactive logon then fails with event 4625, "The
  specified account's password has expired" (0xC0000071). **Verified**
  2026-12-03 in the lab.
  - **Workaround**, which makes a user's existing password valid again
    without changing it. Run on a domain-joined machine, in this order:
    `Set-ADUser <name> -Replace @{pwdLastSet = 0}`, then
    `Set-ADUser <name> -Replace @{pwdLastSet = -1}`. **Verified** 2026-12-03
    on gkaplan. gkaplan and bwalter were reset this way that day.
  - **Permanent fix:** the password expiry directive (PLAN.md M2), then the
    lab's JSON adopts it (M3).

## Developed expertise

- `PasswordNeverExpires` on `New-ADUser`/`Set-ADUser` sets the
  `DONT_EXPIRE_PASSWORD` bit in `userAccountControl`. It applies to one
  account, unlike `MaxPasswordAge`, which is domain-wide. **Inferred**
  (standard AD behaviour, not tested here).

## Hypotheses to test

- **H1:** Setting `PasswordNeverExpires` on an account whose password has
  already expired by age clears `PasswordExpired`, so the user can sign in
  without the `pwdLastSet` workaround. **Hypothesis**, no longer needed by
  the plan (existing users are skipped, DECISIONS.md D4). It matters only
  for a possible 2.0.0 (PLAN.md M4).

## Lab run (2026-12-09, Verified on the lab DC, Windows PowerShell 5.1)

| Run | Exit | Directory objects | GPOs |
|---|---|---|---|
| Before | | 257 | 2 |
| OZO Lab configuration, `-WhatIf` | 0 | 257, no report | 2 |
| The same, for real | 0 | 479 | 26 |
| The same again | 0 | 479 | 26 |
| Edge cases (missing parent OU, bad link, unknown group, rejected password) | 1 | 495, report written | 28 |

Also right: UPN `@contoso.com`, computer `t100pc$`, title, division and
employee ID, `PasswordNeverExpires` from default, override and absent, a
parent group later in the file, a duplicate entry's parents, and an OU named
`Sales, EMEA`. The "already exists" messages weren't seen, because a
PowerShell Direct session isn't interactive and prints no table.

## Mutants (Pshelly, 2026-12-09, all killed; not yet Contesta's)

noshould (no `SetShouldExit`), notfound-always (every lookup error counts as
not found), json-leak (parse error text logged), nest-existing (nests groups
that already existed), dnsroot (UPN from `Name`), nodefault (no
`ADUserDefaults`), truthy (`$false` expiry dropped), move-nogate (moves skip
`ShouldProcess`), default-cfg, pwd-leak, noexit, movefail.

## Lab run 2 (2026-12-09, Verified on the lab DC, 5.1)

- A rejected password: exit 1, no account left, and the same on a rerun. A
  corrected password then created the user.
- Finished accounts: `userAccountControl` 512, or 66048 with
  `PasswordNeverExpires`; no `PASSWD_NOTREQD`; the password works.
- BOM-less UTF-8 names arrive intact (checked by code point).
- Malformed JSON with a marker: nothing in the event logs or the output.
- A GPO links to an OU made in the same run.
- **PowerShell 7 can't run the script:** `#Requires` says "The module
  'GroupPolicy' cannot be found" even with RSAT installed, because that module
  loads there only through Windows PowerShell compatibility. Tested on the lab
  client, 7.6.11. Whether 0.0.2, which didn't require it, ran there is unknown.
- The lab's test objects are under `OU=T101`.

## Mutants, second session (Pshelly, all killed on 5.1)

`utf8-*` and `json-pipe` survive on PowerShell 7, where they're equivalent
(`json-pipe`: Inferred): judge them on 5.1. Harness: the scratchpad, rebuilt
from these descriptions.

- **Password:** pw-noremove, pw-removename, pw-noenable, pw-notreqd-new,
  pw-notreqd-set, pw-noreset, pw-quiet, pw-left-quiet, pw-leak,
  pw-enabledfirst, pw-label, pw-confirm, pw-removeany, guid-null, guid-empty.
- **JSON:** utf8-lenient, utf8-none, utf8-nofallback, utf8-relpath, json-bind,
  json-pipe, json-nounwrap.
- **Late errors and rows:** row-nolog, row-late, late-now, late-drop,
  late-nosafe, late-nofail (replaces movefail).
- **Report:** cell-raw, cell-passthru, cell-link.
- **One DC:** dc-password, dc-dynamic, dc-noname, dc-lostserver.

## Contesta's audit (2026-12-09): green and sound, 195/195

Killed: A1-A7 (accounts), B1-B5 (one DC), C1-C7 (exit codes; C1-C3 the
session guard), D1-D5, D7-D11, D13, D14 (JSON; D1, D3, D13 and D14 only on
5.1), E1-E3, E5-E7, E9, E11, E12, E14 (late errors and report), F1-F3
(declined prompts), G1-G3, G6-G12, G14, G17, G18 (objects; G9 on 7 only),
N1-N4 (prompts and unexpected errors). Survived, low: E4, E10, E13 (log line,
console table, several messages), G4, G5 (numeric values), G15 (default
OutDir), G19 (wording). Equivalent: B6, D6, D12, E8, G16.

`-Confirm` on a script run with `-File` also makes module functions prompt; in
a new runspace it doesn't. **Verified** (Pshelly); the cause is Inferred.

## Contesta's rerun (2026-12-09, third session): green and sound, 197/197

Mutants of the example JSON, all killed: E1 a delegate group moved to
OU=IT,OU=Groups; E2 phardy in a local administrators group; E3 a share group
nested in a delegate group; E4 adm-phardy moved to People; E5 adm-phardy in a
share group; E6 phardy removed; E7 GPO linked to Privileged's Accounts; E8 to
the domain root; E9 adm-phardy renamed; E10 adm-phardy without groups;
E11-E13 the Privileged, Accounts or Staging OU removed; E14 phardy moved to
Privileged's Groups with rights; E15 phardy in Domain Admins; E16 and X3
svc-backup in a delegate group; E17 DFS Delegates removed; E18 and X2 default
objects into Privileged; E19 share nesting removed; E20 DFS Delegates nested
in a share group; X1 Privileged's Groups OU removed. Survived, low: X4-X8
(an ordinary user, service account, computer, share group or contact, without
rights, moved into Privileged).
