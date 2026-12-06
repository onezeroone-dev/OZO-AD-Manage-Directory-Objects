# Status: resume here

Last handoff: 2026-12-03

The project has a draft plan to add an operator-controlled password expiry
directive to the JSON configuration, and to fix six pre-existing issues on
the same branch:
[plans/ozo-ad-manage-directory-objects-password-expiry-plan-1.md](plans/ozo-ad-manage-directory-objects-password-expiry-plan-1.md).
The human answered its open questions on 2026-12-03
([DECISIONS.md](DECISIONS.md) D4). The directive applies only to users the
script creates, and existing objects stay untouched. No code has been
written. Work happens on the `password-expiry` branch. The project has
**no automated tests**, which is a critical gap, and the plan includes a
Pester suite.

## Blocker

The human hasn't approved the revised plan yet. Coding is deferred to a
later session at their request.

## Next steps

1. Ask the human to approve the revised plan, then mark it Selected in
   [PLAN.md](PLAN.md) and in the plan's status line.
2. Build the Pester suite skeleton under `tests/` (AST-loaded classes,
   stubbed AD cmdlets) and get one test passing for today's behaviour
   (no directive → `New-ADUser` parameters unchanged), before changing any
   code.
3. Implement the plan's "Code changes" and "Documentation" sections, and add
   the feature's test cases.
4. Fix the plan's pre-existing issues, one regression test each. Ask Pshelly
   to confirm each issue first.
5. Run Pshelly and Commela reviews in parallel, as the plan's "Reviews"
   section describes. Fix their findings.
6. Lab verification with new test users (plan section "Lab verification").
   The lab client's evaluation expires on 2026-12-27; check
   `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md` for dates first.
7. **Sample contact (the human, 2026-12-05; do it whenever this repo is
   next edited):** in `../ozo-ad-manage-directory-objects-EXAMPLE.json`
   (around `:15`), replace the contact "William Gates" with "Avery Example",
   `aexample@contoso.com`, `+1-206-555-0100`, matching OZO-Lab's
   configuration (OZO-Lab DECISIONS.md D10). Why: Lawra rated a famous real
   person's name at Microsoft's example domain a low risk, and
   `555-0100` to `555-0199` is the range reserved for fiction. Check the
   README and tests for the old values too.

## Done but unverified

- Nothing executable has changed.

## Open questions

- None. Q1–Q3 are answered in DECISIONS.md D4.
