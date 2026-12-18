# OZO AD Manage Directory Objects Change Log

|Date|Version|Comment|
|----|-------|-------|
|2026-Dec-16|1.0.1|Upgrading: requires OZO 1.10.0 or later and, new in this version, the OZOStrings module, version 1.5.0 or later. The script now uses `Test-OZOProcessScript` from OZO and `ConvertTo-OZOExcelLiteral` from OZOStrings in place of its own code for the same jobs.|
|2026-Dec-16|1.0.1|Changed: in the Excel report, text that starts with `=` is no longer written with an apostrophe in front of it; the cell now shows exactly the original text, as plain text. Text that starts with `+`, `-`, `@`, a tab, line feed, vertical tab, form feed, carriage return or space is now also written as plain text, so it is never run as a formula or turned into a number. The `-PassThru` objects, exit codes and log messages are unchanged.|
|2026-Dec-10|1.0.0|Upgrading: the script exits with code 1 if the configuration or the environment is invalid, any entry fails, a default object can't be moved, or the report can't be written. Earlier versions reported most failures only in the log or the report, so check any scheduled task or script that runs this one.|
|2026-Dec-10|1.0.0|Upgrading: the example configuration's passwords are now empty. The ones in 0.0.1 and 0.0.2 are public; change the password of any account that you created with one.|
|2026-Dec-10|1.0.0|Upgrading: new users' user principal names use the domain's DNS name (`user@contoso.com`). Earlier versions used its short name (`user@contoso`); existing users aren't changed.|
|2026-Dec-10|1.0.0|Upgrading: requires ImportExcel 7.8.10, OZO 1.9.1 and OZOLogger 1.2.1 or later. OZOAD and OZOFiles are no longer needed.|
|2026-Dec-10|1.0.0|Upgrading: creating users also needs the right to delete users, so that an account whose password is rejected can be removed.|
|2026-Dec-10|1.0.0|Upgrading: an entry with a missing key, a failed lookup, a failed group membership or a failed GPO link is now reported as a failure. Earlier versions treated a failed lookup as a missing object, and the last two as successes.|
|2026-Dec-10|1.0.0|Upgrading: new users now get the given name, surname, display name, title, division and employee ID in the configuration. Earlier versions ignored the title, division and employee ID. Other people in the domain may be able to read them, so remove any that you don't want in Active Directory.|
|2026-Dec-10|1.0.0|Upgrading: the script runs only in Windows PowerShell 5.1. PowerShell 7 refuses to run it, because it can't find the GroupPolicy module there.|
|2026-Dec-10|1.0.0|Added: `PasswordNeverExpires`, for every new user in `ADUserDefaults` or for one user in `ADUsers`. Without it, passwords expire as the domain's policy says, as before.|
|2026-Dec-10|1.0.0|Added: `-PassThru`, and `-WhatIf` and `-Confirm` for every change and for the report.|
|2026-Dec-10|1.0.0|Changed: groups are added to their parent groups after every group is created, so a parent group can come later in the configuration.|
|2026-Dec-10|1.0.0|Changed: the whole run uses one domain controller.|
|2026-Dec-10|1.0.0|Changed: if the report can't be written, the results are logged instead.|
|2026-Dec-10|1.0.0|Changed: the example configuration puts the delegate groups, the local administrator groups and separate `adm-*` accounts for administrators in a Privileged OU, on which nothing should be delegated. Everyday accounts are only in share groups. If you ran the earlier example, its groups and memberships stay as they are.|
|2026-Dec-10|1.0.0|Changed: the copyright and license notices name the copyright holder and say GPL-2.0-only. The license is still the GNU General Public License, version 2.|
|2026-Dec-10|1.0.0|Fixed: a computer entry no longer crashes the script.|
|2026-Dec-10|1.0.0|Fixed: a user whose password is rejected no longer leaves a disabled account, which the next run skipped as one that already exists; the script removes the account, so the next run can try again.|
|2026-Dec-10|1.0.0|Fixed: with `-Confirm` in a session that can't prompt, each entry fails and the script exits with code 1. An unexpected error also makes it exit with code 1.|
|2026-Dec-10|1.0.0|Fixed: in Windows PowerShell 5.1, accented characters in a UTF-8 configuration file, and the default configuration path.|
|2026-Dec-10|1.0.0|Security: PowerShell's module logging no longer records the passwords in the configuration, and the report's cells are never written as formulas or links.|
|2026-Sep-28|0.0.2|Documentation updates.|
|2026-Sep-27|0.0.1|Testing release.|
