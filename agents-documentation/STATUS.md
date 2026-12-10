# Status: resume here

Last handoff: 2026-12-09 (third session)

**1.0.0 is ready for `merge-release`.** The human has answered every
question (DECISIONS.md D7). Contesta: **green and sound, 197/197** on
PowerShell 7 and Windows PowerShell 5.1. PaulBlart and Lawra: clear to
release. Commela's documentation is done. Proven on the lab DC. Release it
together with
[OZO-AD-Manage-Delegations](https://github.com/onezeroone-dev/OZO-AD-Manage-Delegations)
1.0.0.

## Blocker

None.

## Next steps

1. `merge-release`, **this repo first**: the Delegations README links to this
   repo's example on `main`. Set the CHANGELOG's 1.0.0 dates (2026-Dec-09) to
   the release date. Merge and tag on GitHub before publishing, because the
   Gallery page links to `main`.
2. The human publishes with OZO-Publish-PowerShell 2.0.0 (the Gallery has
   0.0.1). Then update the Unified AD JSON Schema page on onezeroone.dev.
3. The human, optional: the GitHub description ("users and groups") is out of
   date; Lawra suggests "Creates Active Directory objects from a JSON
   configuration file." The remote branch `password-expiry` can be deleted if
   nothing on it is needed.
4. OZO Lab raises its pins (the global project's STATUS).
5. **1.1.0:** an opt-in key that makes new users change their password at
   first logon (D7).

## Done but unverified

- `-Confirm` answered by hand in a real console (tested with a scripted host).
- A domain with several domain controllers, or a site whose nearest one is
  read-only (DECISIONS.md D6).

## Open questions for the human

None.
