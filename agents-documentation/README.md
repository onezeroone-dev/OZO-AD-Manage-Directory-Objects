# Agent documentation: OZO AD Manage Directory Objects

`ozo-ad-manage-directory-objects.ps1` builds an Active Directory structure
from a JSON file: OUs, computers, contacts, groups, empty GPOs and users. It
is published to the PowerShell Gallery as a **general-purpose tool**. The
OZO AD Lab build uses it, but it must keep working for anyone's domain, so
lab-specific behaviour must never become the default.

These files carry project state between sessions. They're written for an
agent, but they're readable by the human. They're maintained by the
`handoff` skill.

## Reading order for a new session

1. [STATUS.md](STATUS.md): where things stand and what to do next. Start here.
2. [PLAN.md](PLAN.md): goals and milestones, done and pending.
3. [KNOWLEDGE.md](KNOWLEDGE.md): facts, commands, pitfalls and expertise.
4. [DECISIONS.md](DECISIONS.md): why things are the way they are.
5. [SOURCES.md](SOURCES.md): research references.
6. [LOG.md](LOG.md): session history, if you need more context.

Approved plans are kept in [plans/](plans/), named
`<project>-<subject>-plan-<variant>.md`.

## Other project docs

- [../README.md](../README.md): user docs (install, parameters, JSON overview).
- [../CHANGELOG.md](../CHANGELOG.md): release history.
- [../ozo-ad-manage-directory-objects-EXAMPLE.json](../ozo-ad-manage-directory-objects-EXAMPLE.json): example configuration.
- OZO AD Lab notes (access, credentials, pitfalls): `~/Git/Orchestrator/claude/labs/ozo-ad-lab.md`.

## Project handoff rules

- Backwards compatibility is critical: the script is on the PowerShell
  Gallery. A JSON file without a new key must behave exactly as before.
- Any release bumps `.VERSION` in the script's `PSScriptInfo` and adds a
  `CHANGELOG.md` row.
- New JSON elements are documented in `../README.md` and the example JSON,
  and the human is reminded about the Unified AD JSON Schema page on
  onezeroone.dev.

## Contributors

Agents who have worked on this project. Each handoff adds anyone new.
Commela builds the root README credits from this list.

- Claude (consultant): planning, coordination, lab runs
- Pshelly: the 1.0.0 rewrite and the test suite, and the 1.0.1 switch to the OZO and OZOStrings module functions with its tests
- PaulBlart: the security review and its recheck; asked for the test against the real ImportExcel (1.0.1)
- Commela: the 1.0.0 documentation and the 1.0.1 wording pass
- Lawra: the licensing, trademark and privacy review
- Contesta: the test audits of 1.0.0 and 1.0.1
