# Status: resume here

**Released: v1.0.1** (2026-12-18, PR #4, merge `ca908d4`, https://github.com/onezeroone-dev/OZO-AD-Manage-Directory-Objects/releases/tag/v1.0.1),
consolidation Phase 4. **On the PowerShell Gallery, signed and verified**
(2026-12-18): the human published it with OZO-Publish-PowerShell 2.0.2; the
tool's `-VerifyOnly` says Verified, and the consultant's nupkg check passed
(id, version, Valid Sectigo signature with timestamp, script equal to the tag).

**1.0.1 on `development` (2026-12-16, not released):** Phase 2 of the Orchestrator function consolidation (`~/Git/Orchestrator/claude/plans/orchestrator-function-consolidation-plan-1.md`). The script uses OZO 1.10.0 `Test-OZOProcessScript` and OZOStrings 1.5.0 `ConvertTo-OZOExcelLiteral` (a new prerequisite); report cells change (no apostrophe; `+ - @`, tab, CR now guarded); see CHANGELOG 1.0.1 and LOG.md. **Open, for the consultant and the human:** `[OZOADObject]::GetValue` was *not* switched to `Get-OZOPropertyValue`, against the consultant's decision, because binding a user entry to `-InputObject` puts its password in the parameter binding that module logging records (D6); the two password trace tests fail with the switch. Tests: 222 passed, 9 skipped (ImportExcel not installed) on 7 and 5.1; 231 with ImportExcel. Next: that decision; Contesta audit; AD lab check of the report cells (Phase 3); release after OZO 1.10.0 and OZOStrings 1.5.0 are on the Gallery; Commela for README and help wording.

Last handoff: 2026-12-10

**[1.0.0](https://github.com/onezeroone-dev/OZO-AD-Manage-Directory-Objects/releases/tag/v1.0.0) is released**, on GitHub and the PowerShell
Gallery (2026-12-10). The Gallery package was verified against the tag, the old
Gallery versions are unlisted, and the
[Unified AD JSON Schema page](https://onezeroone.dev/ozo-unified-ad-json-schema/)
matches this version. Contesta: green and sound, 197/197 on PowerShell 7 and
5.1. This release cycle is finished.

## Blocker

None.

## Next steps

1. **1.1.0, when the human wants it:** an opt-in key that makes new users
   change their password at first logon (DECISIONS.md D7). When it's released,
   the schema page needs the new key too.

OZO Lab is raising its pins to 1.0.0
(`~/Git/Orchestrator/claude/global-projects/ozo-lab/PINS.md`); nothing to do
here unless a lab build finds a bug.


## Done but unverified

- `-Confirm` answered by hand in a real console (tested with a scripted host).
- A domain with several domain controllers, or a site whose nearest one is
  read-only (DECISIONS.md D6).

## Open questions for the human

None.
