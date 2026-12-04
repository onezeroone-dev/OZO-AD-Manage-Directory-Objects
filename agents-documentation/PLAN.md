# Plan

## Goal

A reliable, backwards-compatible, tested script that builds a complete AD
structure from JSON for any domain, including the OZO AD Lab.

## Milestones

Legend: `[x]` done · `[~]` in progress · `[ ]` pending · `[-]` dropped

- [ ] **M1: Automated test suite**: a Pester 5 suite that runs on a workstation with AD mocked. Part of the M2 plan.
- [ ] **M2: Password expiry directive (0.1.0)**: `ADUserDefaults.PasswordNeverExpires` plus a per-user override, documented, tested, reviewed by Pshelly and Commela, verified in the lab, plus fixes for six pre-existing issues. Plan: [plans/ozo-ad-manage-directory-objects-password-expiry-plan-1.md](plans/ozo-ad-manage-directory-objects-password-expiry-plan-1.md)
- [ ] **M3: Lab adopts the directive**: OZO-AD-Lab's `ozo-ad-lab-configuration.json` sets it, after 0.1.0 is on the Gallery.
- [ ] **M4: Possible 2.0.0, manage existing objects**: decide whether and how the script should update objects that already exist (for example, apply `PasswordNeverExpires` to existing users). Not planned yet; see DECISIONS.md D4.

## Plan variants

| Plan file | Status | Notes |
|---|---|---|
| `plans/ozo-ad-manage-directory-objects-password-expiry-plan-1.md` | Draft | Q1–Q3 answered 2026-12-03 (D4); awaiting approval of the revised plan. |
