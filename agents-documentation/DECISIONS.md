# Decisions

Append-only. Newest at the bottom. To change a decision, add a new entry that
supersedes the old one, and note that in the old entry.

## D1: Password expiry is set per user, with a JSON-wide default (2026-12-03, proposed)

- **Decision (proposed; Q2 answered in D4, the design itself awaits approval):** an optional
  `ADUserDefaults.PasswordNeverExpires` plus an optional per-user
  `PasswordNeverExpires`. Absent means today's behaviour.
- **Alternatives:** (a) per-user key only: verbose for 21+ users;
  (b) a top-level boolean such as `ADUsersPasswordsNeverExpire`: no room for
  other defaults later; (c) change the domain's `MaxPasswordAge`: affects
  built-in accounts and users the script didn't create, which is too broad
  for a general-purpose tool.
- **Why:** the script is general-purpose, so the directive has to be scoped
  to the accounts it manages, opt-in, and named after the AD flag it sets.
- **Revisit if:** the human wants a domain-policy option (plan Q2).

## D2: Branch for the work (2026-12-03; superseded by D5)

- **Decision:** work on `password-expiry`, published to origin. The human
  squash-merges to main.
- **Alternatives:** none considered.
- **Why:** the human asked for a branch.
- **Revisit if:** never.

## D3: The expired-password lab note lives in this project (2026-12-03)

- **Decision:** moved the "domain user passwords have expired" note from
  `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md` into
  [KNOWLEDGE.md](KNOWLEDGE.md). The lab file keeps a one-line pointer.
- **Why:** the human didn't want it loaded in every project and session.
  This project is where the fix will be made.
- **Revisit if:** the lab adopts the directive (M3). Then the pointer can go.

## D4: Answers to the plan's open questions (2026-12-03, the human)

- **Decision:**
  - **Q1:** the directive applies only to users the script creates.
    Existing users are still skipped.
  - **Q2:** no domain-wide `MaxPasswordAge` option for now.
  - **Q3:** fix the six pre-existing issues on `password-expiry`.
- **Alternatives:** Q1, applying the directive to existing users (the
  consultant's recommendation); Q3, a separate branch.
- **Why:** the script is designed to run against a new, empty directory.
  The lab is rebuilt when it breaks or its evaluations expire, not repaired.
  Acting on existing objects needs more thought, so it is a possible 2.0.0
  topic.
- **Revisit if:** work on a 2.0.0 that manages existing objects begins.

## D5: Scope of 1.0.0 (2026-12-09)

- **Decision (the human):** implement everything in the plan and release **1.0.0**;
  exit 1 on any failure; the example stops granting delegates control of the two
  default domain policies. The consultant works independently and decides details.
- **Common design (both AD scripts, the consultant):**
  - Follow OZO-PowerShell-Script-Template: header, licence notice, strict mode,
    `OZOMain` taking the script's `$PSCmdlet`, a `Success` property, `exit 1`.
  - `-WhatIf`/`-Confirm`: our own `ShouldProcess` around every change and the
    Excel report. Default `ConfirmImpact`, never `High`: prompts would stall
    unattended runs. Under `-WhatIf` the checks still run and each row's message
    says it would be done.
  - Exit 1 when the configuration or environment is invalid, any row fails, or
    the report can't be written. "Already exists; skipping" is success. One
    bad row never stops the others, and the report is always written.
  - New opt-in `-PassThru` writes the result objects to the pipeline.
  - `#Requires` lists every module used and nothing else; modules on the
    Gallery stay out of `.EXTERNALMODULEDEPENDENCIES` (it makes
    `Install-Script` skip them), RSAT modules (not on the Gallery) go in it.
    Minimum versions OZO 1.9.1, OZOLogger 1.2.1 and ImportExcel 7.8.10 (the
    human, 2026-12-09); the RSAT modules stay unversioned.
  - Existing JSON configurations and parameters keep working.
  - Pester suite: `Tests/Unit` + `Tests/Invoke-UnitTests.ps1` (model:
    OZO-Lab-Create-VMs), passing on PowerShell 7 and 5.1 without RSAT, each bug
    with a test that fails on the 0.0.2 code.
- **This script:** the password-expiry plan (D1, D4) plus:
  - **Verified on the lab DC, 2026-12-09:** `Get-ADComputer -Identity` throws for
    `$null` *and* for a computer that doesn't exist, whatever `-ErrorAction` says,
    so any `ADComputers` entry crashed the script; `(Get-ADDomain).Name` is
    `contoso`, so UPNs were `user@contoso`: use `DNSRoot`.
  - Only "not found" (`ADIdentityNotFoundException`) leads to creating an
    object; any other lookup error is a failed row.
  - No `ADDefaultObjectsOUs` (or no `Users`/`Groups` key): don't move those
    objects. Move errors are logged and fail the run, but never crash it.
  - New users also get `GivenName`, `Surname`, `DisplayName`, and `Title`,
    `Division` and `EmployeeID` (as a string) when the JSON has them.
  - Group nesting is a second pass, for groups created in this run only, so a
    parent may come later in the file and a duplicate entry's parents count.
    Groups that existed before the run aren't touched.
  - Failed group adds and GPO links make the row fail. Existing OUs, groups and
    users get the same "already exists; skipping" message as the others.
  - README drops OZOAD and OZOFiles (unused).
- **Supersedes:** the version (0.1.0) in D1's plan, and D2 (the branch is now
  `development`).

## D6: The rejected-password fix and the security fixes (2026-12-09, the consultant)

- **Decision:**
  - A user is created disabled and without a password, then gets its
    password, then is enabled. If a later step fails, the account is removed
    by the GUID this run received, **never by name**, so nobody else's account
    can be deleted.
  - One domain controller (from `Get-ADRootDSE`) serves a whole run, because
    three calls per user could otherwise reach a DC that hasn't replicated.
  - PaulBlart's findings that don't change what operators get were fixed at
    once; the ones that do wait for the human (STATUS.md, "Open questions").
  - The configuration is read as strict UTF-8, falling back to the old
    reading, and parsed with `JsonObject.ConvertFromJson`, because module
    logging records everything bound to `ConvertFrom-Json`, passwords
    included.
  - If the report can't be written, every row goes to the event log.
- **Alternatives:** leave the account and say so in the row; use the PDC
  emulator (the GPO cmdlets' own default) for everything.
- **Why:** a rerun should retry, not report "already exists".
- **Revisit if:** a site whose nearest DC is read-only reports GPO failures.

## D7: The human's answers before 1.0.0 (2026-12-09, the human)

- **Decision:** Windows PowerShell 5.1 only; moving the built-in accounts with
  `ADDefaultObjectsOUs` stays documented, not prevented; changing the password
  at first logon waits for 1.1.0 as an opt-in; the README credit wording is
  right; the example is redesigned now, so that no delegate group can change
  its own members or rights.
- **The example (the consultant):** `OU=Privileged` (sub-OUs Groups and
  Accounts) holds the delegate and local administrator groups and separate
  `adm-*` accounts; everyday accounts are only in share groups; a Staging OU
  for joining workstations; no IT AD Delegates or IT GPO Delegates group.
  It pairs with the Delegations example, whose test suite holds a copy.
