# OZO AD Manage Directory Objects Change Log

|Date|Version|Comment|
|----|-------|-------|
|2026-Dec-09|1.0.0|Added `ADUserDefaults.PasswordNeverExpires` and the per-user `PasswordNeverExpires`; `-WhatIf`, `-Confirm` and `-PassThru`; and exit code 1 on any failure. New users also get their given name, surname, display name, title, division and employee ID. Groups are nested after all of them are created. Fixed computers (the script crashed), user principal names (now use the domain's DNS name), entries with missing keys, failed lookups treated as missing objects, failed group adds and GPO links reported as successes, and the default configuration path in Windows PowerShell 5.1. Requires ImportExcel 7.8.10, OZO 1.9.1 and OZOLogger 1.2.1 or later; no longer needs OZOAD and OZOFiles.|
|2026-Sep-28|0.0.2|Documentation updates.|
|2026-Sep-27|0.0.1|Testing release.|
