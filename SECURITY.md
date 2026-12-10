# Security policy

## Supported versions
Only the latest release of OZO AD Manage Directory Objects gets security fixes.

## Reporting a vulnerability
Please report security problems privately, not in a public issue:

- **Preferred:** use GitHub's private vulnerability reporting: on this repository's **Security** tab, select **Report a vulnerability**.
- **Or by email:** alievertz@onezeroone.dev.

Say which release you used, what you found and how to reproduce it. Remove real passwords, user names and domain names from any configuration or report you send. This is a one-person project maintained in spare time: reports are read and answered as soon as possible, but there's no guaranteed response time, and fixes come with no warranty (see [License](README.md#license)).

## Risks accepted by design
Reports about these alone aren't treated as vulnerabilities. [The README says how to protect the files](README.md#protecting-the-configuration-file-and-the-report).

- **The configuration file holds passwords as plain text.**
- **Whoever can change the configuration file can use the domain rights of the person who runs the script.**
- **The Excel report shows the names of the directory's objects.**

A way for a password to reach the log, the messages or the report is still worth reporting.
