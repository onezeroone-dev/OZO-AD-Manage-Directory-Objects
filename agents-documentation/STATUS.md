# Status: resume here

Last handoff: 2026-12-09 (second session)

**1.0.0 is finished and ready for `merge-release`**, once the human has
answered the questions below. Contesta: **green and sound, 195/195** on
PowerShell 7 and Windows PowerShell 5.1. PaulBlart: clear to release. Lawra:
no blocker. Commela's documentation is done. Proven on the lab DC
([KNOWLEDGE.md](KNOWLEDGE.md), "Lab run 2"). Release it together with
[OZO-AD-Manage-Delegations](https://github.com/onezeroone-dev/OZO-AD-Manage-Delegations)
1.0.0.

## Blocker

None in this repo. Delegations 1.0.0 waits on one decision by the human.

## Next steps

1. Ask the human the open questions below, and make any change they choose
   (Pshelly, failing test first; then Contesta reruns).
2. `merge-release`. Set the CHANGELOG's 1.0.0 dates (2026-Dec-09) to the
   release date. Merge and tag on GitHub **before** publishing, because the
   Gallery page links to `main`.
3. The human publishes with OZO-Publish-PowerShell 2.0.0 (the Gallery has
   0.0.1). Then update the Unified AD JSON Schema page on onezeroone.dev.
4. The human, optional: the GitHub description ("users and groups") is out of
   date; Lawra suggests "Creates Active Directory objects from a JSON
   configuration file." The remote branch `password-expiry` can be deleted if
   nothing on it is needed.
5. OZO Lab raises its pins (the global project's STATUS).

## Done but unverified

- `-Confirm` answered by hand in a real console (tested with a scripted host).
- A domain with several domain controllers, or a site whose nearest one is
  read-only (DECISIONS.md D6).

## Open questions for the human

1. **PowerShell 7:** 1.0.0 can't run there, because `#Requires` can't find
   GroupPolicy. 0.0.x didn't require it, so it may have run there (untested).
   Accept (the consultant's suggestion; the CHANGELOG says so)?
2. **`ADDefaultObjectsOUs`** moves everything in `CN=Users`, including krbtgt
   and Domain Admins. Documented. Skip the built-in privileged ones?
   Suggestion: leave as documented.
3. **Initial passwords** aren't forced to change at first logon. Suggestion:
   an opt-in key in 1.1.0.
4. **The README credits** say the human "directed and reviewed all of this
   work". Right?
