# Session log

## 2026-12-19 (README credit: Claude only)

Agents: the consultant, Commela (README edit), Lawra (wording review).
- Acknowledgements in the root README now credits Claude (Anthropic) and Claude Code only,
  not individual agents (the human's decision; wording rules in Orchestrator
  `claude/agents/commela.md`). Contributors below stays the internal record.
- Documentation only; no tests run. Before a release, check the credit's versions
  ("Version N was" versus "and later") still match.

## 2026-12-18 (release v1.0.1, consolidation Phase 4)

- Agents: consultant (merge-release; the human approved the draft).
- Squash-merged `development` into `main` (PR #4, merge `ca908d4`); release v1.0.1: https://github.com/onezeroone-dev/OZO-AD-Manage-Directory-Objects/releases/tag/v1.0.1. `development` rebuilt from `main`.
- Next: the human publishes with OZO-Publish-PowerShell 2.0.2; the consultant verifies.

Newest first. Use 3–6 lines per session.

## 2026-12-17 (Contesta: pre-publication re-run at `eb80b37`; green)

- Agents: Contesta. Code and tests not edited. Sibling dev modules: OZO-PowerShell-Module `ae7fc37`, OZOStrings-PowerShell-Module `ae1c814` (D12 guard), both `development`.
- Official run, unelevated, the documented commands from the repo root, with ImportExcel 7.8.10 (saved, not installed, in `%LOCALAPPDATA%\Temp\ozo-importexcel-scratch`) added to `PSModulePath`: **262 passed on Windows PowerShell 5.1.26100.10248 and PowerShell 7.6.11** (Pester 6.2.0, Windows 11 10.0.26300), exit 0, none skipped. All 32 real-ImportExcel tests ran.
- Refusal: with only OZO 1.9.1 and OZOStrings 1.4.0 installed, the `#Requires` exit-code tests (`Tests/Unit/Script.Tests.ps1:880`) ran (none skipped) and passed.

## 2026-12-16 (README: module logging verified)

- Agents: Commela
- After PaulBlart's 4103 lab check (`agents-documentation/reviews/paulblart-4103-lab-2026-12-16.md`), the README's module-logging sentence names events 4103 and 800, and the operator advice says to write the configuration file in an editor, not with `ConvertTo-Json` or `Set-Content`. Documentation only.

## 2026-12-16 AD lab run, consolidation Phase 3 (Linny)

- Script 1.0.1 at `966e9e8`, run on the AD lab **DC** (WinPS 5.1.26100.1591) with ImportExcel 7.8.10, OZOLogger 1.2.1 and the dev OZO 1.10.0 (`4a3d60d`) and OZOStrings 1.5.0 (`2159252`). Everything inside a temporary test OU (plus GPO `=Linny P3 GPO`), deleted afterwards. **All checks pass.**
- `-WhatIf`: exit 0, 19 "What if" lines, nothing created, no report. Run A (OUs `Sub` and `+Plus OU`, a computer, six contacts, three groups, the GPO linked to `Sub`, two users): exit 0, all created; `PasswordNeverExpires` and group membership as configured. Run B (the same plus a user with a 3-character password): exit 1; existing objects "already exists; skipping"; the rejected user removed ("the incomplete account was removed"). Missing configuration file: exit 1.
- **Decision 6 guard confirmed** (read with `[OfficeOpenXml.ExcelPackage]`): contacts `=1+1 Contact`, `@At`, `+SUM(1,2)`, `-2+3 Contact`, `https://example.invalid/x`; groups `@P3 DO Group`, `-P3 DO Group`; GPO `=Linny P3 GPO`; user `=Linny User` are String cells with the literal text, empty `.Formula`, no `.Hyperlink`. Ordinary names, `OU=\+Plus OU,...` DNs and Success Booleans unchanged.
- **Passwords:** none of the three (two accepted, one rejected) appeared in the console or `-PassThru` output, either report, or the One Zero One, PowerShell Operational, Windows PowerShell, Application, System or Security logs. The rejected one's 4100 event holds only AD's message. There was **no module logging policy**, so this doesn't cover 4103: PaulBlart's check is still due.
- Seen: OUs the script creates are protected from accidental deletion (the cmdlet's default), so cleaning up a test OU needs them unprotected first.

## 2026-12-16 Commela's follow-up: Get-OZOQualifyingModule null check (tests only)

- Agents: Pshelly (briefed by the consultant).
- `Get-OZOQualifyingModule` throws if `#Requires` gives no minimum version for OZO or OZOStrings; before, `[Version] -ge $null` was always true, so every copy would have qualified.
- Tests: 262 passed with ImportExcel 7.8.10, 240 passed and 22 skipped without, on 7.6.11 and 5.1. PSScriptAnalyzer clean.

## 2026-12-16 Contesta's 1.0.1 gaps closed (tests only)

- Agents: Pshelly (briefed by the consultant). Gap (1) of the audit below was already handled by `Get-OZOChildModulePath`.
- `ConvertTo-OZOTestCell` has direct control tests (10 cases: formula, URL with and without `-NoHyperLinkConversion *`, `-5`, tab+5, `+1+1`, `@SUM(A1)`, `abc`, StringBuilder, Boolean) and a differential test against the real `Export-Excel` when ImportExcel is available. Her surviving mutants now die without ImportExcel: F1 (formula rule removed), F2 (number rule removed, two tests) and F3 (hyperlink rule removed).
- The `-NoGuard` control asserts unguarded `-5`, tab+5 and CR+5 as `[Double]`; a comment says the `+1+1` and `@SUM(A1)` rows can't fail against ImportExcel 7.8.10.
- Skip warnings expand `<Key>` from the test's data (`Tests/Support/OZOTestRunner.ps1`, as in OZO-AD-Manage-Delegations), with 8 tests in `Script.Tests.ps1`.
- Tests: 262 passed with ImportExcel 7.8.10, 240 passed and 22 skipped without, on 7.6.11 and 5.1.26100. PSScriptAnalyzer clean.

## 2026-12-16 Contesta's audit of 1.0.1 (commit 3c9a5ce)

- Agents: Contesta (briefed by the consultant). Verdict: **green and sound, with three gaps open** (for Pshelly). Runs: 222 passed, 9 skipped (ImportExcel not installed) on 7.6.11 and 5.1.26100, Pester 6.2.0; 231 passed with ImportExcel 7.8.10 first on PSModulePath, on both; exit 0 each.
- The `GetValue` pin is real: P1 (`GetValue` returns `Get-OZOPropertyValue -InputObject $Entry -Name $Key`, fakes updated so it runs) killed on 7 and 5.1 by the AST pin and the two password trace tests; P2 (P1 with the AST pin removed) still killed by the trace tests alone. 5.1 child module path includes Program Files (checked; R1 `#Requires` OZO 1.9.1 and R2 OZOStrings dropped are killed on 7 by the child tests and the `#Requires` pin, on 5.1 by the pin only, where the child tests rightly skip).
- Other mutants: S1 (name cell unguarded) killed by 7 tests; F4 (fake parses a StringBuilder's text) killed. Survived: F1, F2, F3 (fake `ConvertTo-OZOTestCell` loses its formula, number or hyperlink rule): nothing checks the fake against ImportExcel. S2 (Messages cell unguarded) killed only by the static count pin; equivalent today, since every message starts with fixed text.
- Gaps: (1) no control test of `ConvertTo-OZOTestCell` (Tests/Support/OZOTestFakes.psm1:236); (2) no real-ImportExcel test that unguarded `-5`, tab+5, CR+5 become `[Double]` (Tests/Unit/ImportExcel.Tests.ps1:64); (3) runner skip warnings show `<Text>` unexpanded (Tests/Invoke-UnitTests.ps1:48; Pester 6.2.0 leaves `ExpandedPath` and `ExpandedName` unexpanded for skipped tests, so the seven skips read the same).

## 2026-12-16 Function consolidation, Phase 2 (1.0.1)

- Agents: Pshelly (briefed by the consultant)
- Replaced `GetCellText` (apostrophe before `=`) and the inline `-File` test with OZOStrings 1.5.0 `ConvertTo-OZOExcelLiteral` and OZO 1.10.0 `Test-OZOProcessScript`; `#Requires` OZO 1.10.0 and OZOStrings 1.5.0 (new). Report cells change (decision 6, CHANGELOG).
- Kept `GetValue`: the switch to `Get-OZOPropertyValue` (all 24 sites, with `@((...))` in `GetList`) matched the old values in every shape but leaked passwords into parameter binding (module logging); the password trace tests caught it. Decision handed back.
- Tests: dev-module functions copied into the fakes by AST; `#Requires` child tests (OZO 1.9.1, OZOStrings 1.4.0, none) that skip only if a qualifying copy is in a folder the child really searches; real-module runs; real ImportExcel test; fake `Export-Excel` records cells as 7.8.10 writes them, plus `Literals`; multi-valued JSON pins (fail with bare `@(Get-OZOPropertyValue ...)`). 222 passed, 9 skipped on 7 and 5.1; 231 with ImportExcel. PSScriptAnalyzer clean.

## 2026-12-10

- Agents: consultant
- Released [1.0.0 on GitHub](https://github.com/onezeroone-dev/OZO-AD-Manage-Directory-Objects/releases/tag/v1.0.0) (PR #3, merge commit `f625cc9`); `development` was rebuilt from `main`.
- The publishing tool's `-WhatIf` run passed every check. The human published to the Gallery; `-VerifyOnly` and a separate signature and byte check both passed. Pins handed to OZO Lab.
- The human updated the Unified AD JSON Schema page (the consultant drafted it in WordPress). OZO Lab's configuration now sets `PasswordNeverExpires`.

## 2026-12-09 (third session)

- Agents: consultant, Pshelly, PaulBlart, Commela, Contesta
- The human answered every question (D7). The example was redesigned with a Privileged OU; run in the lab, no row failed.
- Contesta: green and sound, 197/197; her example mutants E1-E20 are in KNOWLEDGE.md. Ready for `merge-release`.

## 2026-12-09 (second session)

- Agents: consultant, Pshelly, PaulBlart, Commela, Lawra, Contesta
- Fixed the half-made account left by a rejected password, JSON encoding and PaulBlart's compatible findings; all proven on the lab DC.
- Documentation rewritten (Commela), reviewed by Lawra and PaulBlart: clear to release. Contesta's audit ran last.

## 2026-12-09

- Agents: consultant, Pshelly
- The human approved everything in the plan, targeting 1.0.0 (D5), and asked for current Gallery module versions as minimums.
- Pshelly built 1.0.0 and its tests; the consultant ran it on the lab DC. It worked; one bug found (a rejected password leaves a disabled account).
- Reviews deferred at the human's token limit.

## 2026-12-05 (note from the OZO Lab rework)

- Agents: consultant (note only; no work on this repo)
- Added next step 7: replace the "William Gates" sample contact in the example JSON, as decided for OZO-Lab.

## 2026-12-03

- Created and published the `password-expiry` branch.
- Drafted the password expiry plan (variant 1) after reading the script, the example JSON and how the OZO AD Lab installs and configures it.
- Moved the lab's expired-password note into KNOWLEDGE.md and set up `agents-documentation/`.
- Noted six pre-existing issues. None was fixed and no code changed.
- The human answered Q1–Q3 (DECISIONS.md D4): new users only, no domain-wide option, fix the pre-existing issues on this branch. The plan was revised to match.
