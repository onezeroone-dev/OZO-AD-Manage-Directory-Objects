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

## D2: Branch for the work (2026-12-03)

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
