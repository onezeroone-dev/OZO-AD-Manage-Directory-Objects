# Plan

## Goal

A reliable, backwards-compatible, tested script that builds a complete AD
structure from JSON for any domain, including the OZO AD Lab.

## Milestones

Legend: `[x]` done · `[~]` in progress · `[ ]` pending · `[-]` dropped

- [x] **M1: Automated test suite** (2026-12-09, 197 tests; Contesta: green and sound): a Pester 5 suite that runs on a workstation with AD mocked. Part of the M2 plan.
- [x] **M2: Password expiry directive (1.0.0, D5; released 2026-12-10)**: `ADUserDefaults.PasswordNeverExpires` plus a per-user override, documented, tested, reviewed by Pshelly and Commela, verified in the lab, plus fixes for six pre-existing issues. Plan: [plans/ozo-ad-manage-directory-objects-password-expiry-plan-1.md](plans/ozo-ad-manage-directory-objects-password-expiry-plan-1.md)
- [x] **M3: Lab adopts the directive** (2026-12-10): OZO-Lab's `ozo-ad-lab-configuration.json` sets it. It takes effect once the lab raises its pin to 1.0.0.
- [ ] **M4: Possible 2.0.0, manage existing objects**: decide whether and how the script should update objects that already exist (for example, apply `PasswordNeverExpires` to existing users). Not planned yet; see DECISIONS.md D4.

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-ad-manage-directory-objects-password-expiry-plan-1.md` | Done 2026-12-10 | Approved by the human 2026-12-09, with D5 on top; released in 1.0.0. |
