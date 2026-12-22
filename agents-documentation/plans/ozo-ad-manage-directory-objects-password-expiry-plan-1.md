# Plan: operator-controlled password expiry (variant 1)

Status: **Done** 2026-12-10. Approved by the human 2026-12-09 with DECISIONS.md D5 on top, which moved the work into release 1.0.0 (not 0.1.0) and off the `password-expiry` branch; released in 1.0.0 (PLAN.md M2).

Open questions answered by the human on 2026-12-03 (see "Decisions" at the
end).

## Goal

Let the operator say in the JSON configuration whether the passwords of the
users this script creates will expire. The script is a general tool for
building an AD structure and populating it from JSON. The OZO AD Lab is one
consumer, not the only one, so the directive must make sense on any domain,
and leaving it out must change nothing.

## Why

The lab domain uses the default `MaxPasswordAge` of 42 days. The lab was
built on 2026-09-28, and by 2026-12-03 21 lab users had expired passwords
and could not sign in. See
[KNOWLEDGE.md](../KNOWLEDGE.md#pitfalls-and-fixes) for the symptom and the
manual workaround.

## Design

### JSON

Add two optional elements:

1. A new top-level object, `ADUserDefaults`, holding defaults for every
   entry in `ADUsers`. For now its only key is `PasswordNeverExpires`.
2. An optional `PasswordNeverExpires` key on each `ADUsers` entry, which
   overrides the default for that user.

```json
"ADUserDefaults":{
    "PasswordNeverExpires":true
},
"ADUsers":[
    {
        "SamAccountName":"mmartinez",
        "PasswordNeverExpires":false,
        ...
    }
]
```

How the effective value is chosen for each user:

| Per-user key | `ADUserDefaults` key | Result |
|---|---|---|
| present | any | the per-user value |
| absent | present | the default value |
| absent | absent | **not set**: today's behaviour, AD's default (passwords expire) |

The name `PasswordNeverExpires` matches the `New-ADUser`/`Set-ADUser`
parameter and the AD flag it sets, so AD admins will recognise it. Using a
defaults object leaves room for later user defaults (for example
`ChangePasswordAtLogon`) without more top-level keys. See
[DECISIONS.md](../DECISIONS.md) D1 for the alternatives.

### Validation

In `OZOMain.ValidateConfiguration`, after the JSON loads, check that every
`PasswordNeverExpires` present (in `ADUserDefaults` and in each user) is a
JSON boolean (`[Boolean]` after `ConvertFrom-Json`). The string `"true"` is
rejected. On failure, log an error naming the user (or `ADUserDefaults`) and
return `$false`, so nothing is created. That matches how invalid JSON is
handled today, and it fails safe: a typo can't silently leave passwords
expiring, or silently make them never expire.

### Code changes in `ozo-ad-manage-directory-objects.ps1`

1. `OZOMain` constructor (line 88–91): work out each user's effective value
   (table above) and pass it to `OZOADUser`. Pass `$null` for "not set".
2. `OZOADUser` constructor (line 404): take the extra argument. If it isn't
   `$null`, add `PasswordNeverExpires = <value>` to the `New-ADUser`
   splat. If it is `$null`, the splat must be **byte-for-byte what it is
   today**, so existing configurations behave exactly as before.
3. Existing users are **not touched**: they are skipped exactly as today,
   whatever the directive says. The script is designed to run against a
   new, empty directory (decision Q1). Updating existing objects is left
   for a possible 2.0.0.
4. Report: no new column, so the Excel and console output keep their shape.
5. Update the comment-based help `.DESCRIPTION`. It currently says "users
   and groups" only, so mention the other object types too, and the new
   directive.
6. `.VERSION` 0.0.2 → **0.1.0** (new, backwards-compatible feature).

### Documentation

- `README.md`: the "JSON Configuration Definition" section lists no
  elements today. Add at least `ADUserDefaults` and the per-user
  `PasswordNeverExpires`, with the table above and a short warning that
  passwords that never expire suit labs and service accounts, not
  production people accounts.
- `ozo-ad-manage-directory-objects-EXAMPLE.json`: add `ADUserDefaults` and
  one per-user override, so both forms are shown.
- `CHANGELOG.md`: a 0.1.0 row.
- Outside this repo, and for the human to decide: the
  [One Zero One Unified AD JSON Schema](https://onezeroone.dev/ozo-unified-ad-json-schema/)
  page should describe the new elements. `ozo-ad-manage-delegations` reads
  the same JSON file in the lab; it should ignore unknown keys
  (**Inferred**, not checked).

## Tests (the project has none: a critical gap)

The global testing standard requires an automated suite. Add a Pester 5 suite
under `tests/` that runs on a normal workstation with no domain:

- **Loading the classes without running the script.** The script's last
  line runs `[OZOMain]::new(...)`, so dot-sourcing it runs it for real.
  Recommended: the test file parses the script with the PowerShell AST and
  loads only the class definitions, so no production change is needed.
  The alternative is a guard around the last line, which changes how the
  script behaves when dot-sourced. Pshelly to confirm the approach.
- **Stubs and mocks.** Define stub functions for `Get-ADUser`, `New-ADUser`,
  `Set-ADUser`, `Add-ADGroupMember`, `Get-ADDomain`, `New-OZOLogger` and so
  on when the real modules aren't installed, then `Mock` them.
- **Cases for this feature:**
  1. No directive anywhere: `New-ADUser` is called with exactly today's
     parameters (no `PasswordNeverExpires` key).
  2. Default `true`, no override: `New-ADUser` gets `PasswordNeverExpires = $true`.
  3. Default `true`, user override `false`: that user gets `$false`.
  4. No default, user `true`: only that user gets it.
  5. Non-boolean value (`"true"`, `1`): validation fails, nothing is created.
  6. Existing user with the directive set: `New-ADUser` is not called and
     nothing else changes the user (no `Set-ADUser`).
- **One regression test per pre-existing fix** (see that section): each
  fails on the old code and passes on the fix.
- Add the test command to `README.md` and
  [KNOWLEDGE.md](../KNOWLEDGE.md).

## Lab verification (after the unit tests pass)

Worth it here: the behaviour depends on real AD flags. Read
`~/Git/Orchestrator/claude/labs/ozo-ad-lab.md` first.

Existing users are skipped, so the current lab users can't show the
effect. Use new users instead, either on a freshly rebuilt lab or with
throwaway accounts on the current one:

1. On the DC, run the branch's script with a small test JSON: an OU, a
   `ADUserDefaults` of `true`, and three new users (one with no override,
   one overriding to `false`, one overriding to `true`).
2. Check:
   `Get-ADUser -Filter * -SearchBase <test OU> -Properties PasswordNeverExpires | Select-Object SamAccountName,PasswordNeverExpires`.
   Expect True, False, True.
3. Run the same JSON again and confirm the users are reported as existing
   and nothing changes.
4. Run a test JSON with no directive and confirm new users get
   `PasswordNeverExpires` False, as with 0.0.2.
5. Remove the test OU and users afterwards.

The lab client's evaluation expires on **2026-12-27**, and the human
rebuilds the lab rather than extending it.

## Reviews

Once the code, tests and docs are written and the tests pass, and before any
PR:

- **Pshelly**: review the script changes and the Pester suite: correctness,
  PowerShell 5.1 compatibility, backwards compatibility, mock design,
  PSScriptAnalyzer findings.
- **Commela**: review the comments, comment-based help, README, CHANGELOG
  and the example JSON, against the OZO house style.

Run them in parallel and fix what they find. Raise any finding that would
break backwards compatibility with the human first. Give both reviewers the
pre-existing issues below as context, so they can confirm or dismiss them.

## Pre-existing issues to fix on this branch (decision Q3)

All **Inferred** from reading the code on 2026-12-03, not tested. Fix them
on this branch, each with a regression test. Pshelly confirms each one
first. Any fix that changes behaviour beyond the bug goes to the human
before it's made (for example, a stricter `#Requires` fails earlier on a
machine without RSAT, and fixing item 5 must not start updating groups
that existed before the run).

1. Line 219: `Get-ADComputer -Identity $adComputer.Name`. The JSON key is
   `ComputerName`, so `Identity` is `$null`. That is a parameter binding
   error, which `-ErrorAction SilentlyContinue` doesn't suppress. The lab
   JSON has `"ADComputers":[]`, so the lab never hits it.
2. Line 142: `$this.ozoLogger.Write("Failed to get AD domain information.")`
   passes no level, unlike every other call.
3. Line 1: `#Requires` lists ImportExcel, OZO and OZOLogger, but the README
   also lists ActiveDirectory, GroupPolicy, OZOAD and OZOFiles.
4. `OZOADUser` and `OZOADGPO`: a failed group add or GPO link adds a message
   but leaves `Success` True. `OZOADGroup` sets it False in the same
   situation.
5. `OZOADGroup` only nests a group in its parent groups when it creates the
   group. The example JSON lists "IT AD Delegates" twice; the second entry
   carries the nesting, which is then skipped because the group exists.
6. README typos: "comuters", "OZOFiles,and".

## Delivery

1. Implement, test, review, verify in the lab, all on `password-expiry`.
2. The human squash-merges the PR to main and publishes 0.1.0 to the
   PowerShell Gallery.
3. Separate change, in the OZO-AD-Lab repo:
   `Builds/Server/OZO AD Lab/ozo-ad-lab-configuration.json` gets
   `"ADUserDefaults":{"PasswordNeverExpires":true}`. The lab build runs
   `Install-Script ozo-ad-manage-directory-objects -Force`, so it picks up
   0.1.0 from the Gallery on the next rebuild.

## Decisions (the human, 2026-12-03)

- **Q1:** only users the script creates get the setting. Existing objects
  are left alone, as today: the script expects a new, empty directory.
  Updating existing objects is a possible 2.0.0 topic.
- **Q2:** no domain-wide `MaxPasswordAge` option for now.
- **Q3:** fix the pre-existing issues on this branch.
