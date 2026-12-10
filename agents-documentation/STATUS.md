# Status: resume here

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
2. The human, optional: the GitHub description ("users and groups") is out of
   date; Lawra suggests "Creates Active Directory objects from a JSON
   configuration file." The remote branch `password-expiry` can be deleted if
   nothing on it is needed.

OZO Lab is raising its pins to 1.0.0
(`~/Git/Orchestrator/claude/global-projects/ozo-lab/PINS.md`); nothing to do
here unless a lab build finds a bug.


## Done but unverified

- `-Confirm` answered by hand in a real console (tested with a scripted host).
- A domain with several domain controllers, or a site whose nearest one is
  read-only (DECISIONS.md D6).

## Open questions for the human

None.
