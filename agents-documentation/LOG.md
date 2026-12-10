# Session log

Newest first. Use 3–6 lines per session.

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
