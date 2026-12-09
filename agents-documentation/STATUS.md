# Status: resume here

Last handoff: 2026-12-09

**1.0.0 is built on `development`** (Pshelly): the password expiry directive,
every fix in the plan and [DECISIONS.md](DECISIONS.md) D5. Unit tests:
**126/126 on PowerShell 7 and 5.1**, PSScriptAnalyzer clean. **Proven on the
lab DC** (2026-12-09; results in [KNOWLEDGE.md](KNOWLEDGE.md), "Lab run").
Not yet reviewed by PaulBlart, Commela, Lawra or Contesta. Release it
together with OZO-AD-Manage-Delegations 1.0.0.

## Blocker

None.

## Next steps

1. **Fix: a rejected password hides a half-made account.** When AD refuses a
   password, `New-ADUser` fails but leaves a **disabled** account (Verified in
   the lab: `t100c`). The next run finds it and calls it "already exists", a
   success. Decide the fix with Pshelly (for example, remove an account this
   run just created, or say so in the row's message), failing test first.
2. Pshelly: fix anything the reviews find. Reviews, in order: PaulBlart
   (including plaintext passwords in the JSON, and module logging of
   `ConvertFrom-Json` input), then Commela (help, README, CHANGELOG, agent
   credits; help edits need a test run, and `.NOTES` must end "for details."),
   then Lawra (README has no Trademarks section).
3. Contesta: audit and official run, once the editing is finished. Pshelly's
   12 mutants, all killed: noshould, notfound-always, json-leak,
   nest-existing, dnsroot, nodefault, truthy, move-nogate, default-cfg,
   pwd-leak, noexit, movefail (meanings in KNOWLEDGE.md).
4. The human: `merge-release`, then publish with OZO-Publish-PowerShell 2.0.0
   (the Gallery still has 0.0.1). Remind them about the Unified AD JSON
   Schema page on onezeroone.dev.
5. Then OZO Lab: raise its pins and set `ADUserDefaults.PasswordNeverExpires`
   (the global project's STATUS).

## Done but unverified

- Not run on a real domain: `-Confirm` prompts; PowerShell 7 (GroupPolicy is
  probably refused by `#Requires` there, so the README's "5.1 or later" may
  need to say 5.1 only); a nested OU whose name needs escaping as a `Path`
  other than `Sales, EMEA`, which works.

## Open questions

- Windows PowerShell 5.1 reads BOM-less UTF-8 JSON as ANSI, which garbles
  accented names. Reading as UTF-8 would break ANSI files. Leave it, or
  document "save as UTF-8 with BOM"? (Same question in Delegations.)
