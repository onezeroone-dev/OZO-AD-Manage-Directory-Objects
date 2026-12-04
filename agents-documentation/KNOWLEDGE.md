# Knowledge

Labels: **Verified** (observed or tested, with evidence) · **Inferred**
(reasoned, not tested) · **Hypothesis** (to be tested)

## Environment and commands

- **No automated tests exist yet** (2026-12-03). Once the Pester suite from
  the password expiry plan exists, put its exact command here and in
  `../README.md`.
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
- The script's last line runs `[OZOMain]::new(...)`, so dot-sourcing the
  script runs it. Tests must load the classes another way. **Verified** by
  reading the code.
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
