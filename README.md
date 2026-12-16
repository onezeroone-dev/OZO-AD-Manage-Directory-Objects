# OZO AD Manage Directory Objects

## Description
The `ozo-ad-manage-directory-objects` script reads a JSON configuration file and creates the Active Directory objects that it defines: organizational units (OUs), computers, contacts, groups, empty Group Policy objects (GPOs) and users. It's for administrators who are building a new, empty domain, such as a test lab.

For each entry in the configuration, the script records whether it succeeded in an Excel report. One entry that fails doesn't stop the others. An object that already exists is skipped, so it's safe to correct the configuration and run the script again.

> [!WARNING]
> The configuration file holds passwords as plain text, and whoever can change it can use your domain rights. Read [Protecting the configuration file and the report](#protecting-the-configuration-file-and-the-report) before you create one.

## Prerequisites
- A computer that's joined to the domain, and an account with rights to create each kind of object in the configuration. Creating users also needs the right to delete users, because the script [removes an account that it can't finish](#users-and-passwords).
- Windows PowerShell 5.1. PowerShell 7 refuses to run the script, because it can't find the _GroupPolicy_ module.
- The _ActiveDirectory_ and _GroupPolicy_ modules, which are part of the [Remote Server Administration Tools](https://learn.microsoft.com/troubleshoot/windows-server/system-management-components/remote-server-administration-tools).
- The _ImportExcel_ (7.8.10 or later), _OZO_ (1.10.0 or later), _OZOLogger_ (1.2.1 or later) and _OZOStrings_ (1.5.0 or later) modules.

## Installation
This script and the last four modules are published to the [PowerShell Gallery](https://learn.microsoft.com/powershell/gallery/overview). In an Administrator PowerShell session, run:

```powershell
Install-Module -Name ImportExcel, OZO, OZOLogger, OZOStrings
Install-Script -Name ozo-ad-manage-directory-objects
```

If you already have an earlier version of a module, update it with `Update-Module`. If you used version 0.0.1 or 0.0.2 of this script, read the [change log](CHANGELOG.md) before you run this one.

## Protecting the configuration file and the report
**The configuration file holds every new user's password as plain text.** Anyone who can read it can sign in as those users.

**Anyone who can change the file can use your domain rights.** For example, they could add a user of their own to Domain Admins, and the script would create it when you next run it.

So:

- Keep the file in a folder that only administrators can open. Don't use your *Downloads* folder, a share, or the script's own folder: when the script is installed for all users, other users of the computer can read that folder.
- Read the file through before each run, and use `-WhatIf` to see what it would do.
- Delete the file after the run, or at least remove the passwords from it.
- Never commit it to source control. This repository's `.gitignore` covers the default file names only; a file with any other name isn't covered.
- One file can hold the settings for both this script and [OZO AD Manage Delegations](https://github.com/onezeroone-dev/OZO-AD-Manage-Delegations). If you share one, protect it in the same way wherever it's used.

**Treat the Excel report as sensitive too.** It holds no passwords, but it's a map of your directory: the names of its OUs, computers, groups, GPOs and users. Delete it, or keep it in the same folder.

**These files can hold personal data.** The configuration can hold people's names, job titles, email addresses, telephone numbers and employee IDs. The report holds user and contact names, and the event log can too if something fails. Include only what you need, and delete the files when you're done. Your organization is responsible for following any privacy laws and policies that apply to it.

To make a folder that only administrators can open, run this in an Administrator PowerShell session, then create or copy the configuration file there. Don't move it there, because a moved file can keep its old permissions.

```powershell
New-Item -ItemType Directory -Path "C:\Build" -ErrorAction Stop
icacls "C:\Build" /inheritance:r /grant:r "*S-1-5-32-544:(OI)(CI)F" "*S-1-5-18:(OI)(CI)F"
```

The two numbers are the security identifiers of the local Administrators group and the SYSTEM account, which are the same in every language of Windows. Afterwards, open the folder from an Administrator session.

The script never writes a password to its log, messages or report, and it reads the file in a way that PowerShell's module logging (events 4103 and 800) doesn't record. Two things are outside its control:

- Write the configuration file in a text editor, not with `ConvertTo-Json` or `Set-Content` in PowerShell. When module logging is on, it records the values passed to those commands, passwords included.
- After an "Invalid JSON" error, Windows PowerShell keeps the file's text, passwords included, in its `$Error` variable. Close that PowerShell window before you share anything from it.

## Syntax
```powershell
ozo-ad-manage-directory-objects
    [-Configuration <String>]
    [-OutDir <String>]
    [-PassThru]
    [-WhatIf]
    [-Confirm]
    [<CommonParameters>]
```

## Parameters
|Parameter|Description|
|---------|-----------|
|`Configuration`|Specifies the path to the JSON configuration file. The default is `ozo-ad-manage-directory-objects.json` in the script's folder.|
|`OutDir`|Specifies the folder for the Excel report. The default is the current location.|
|`PassThru`|Writes one result object to the pipeline for each entry in the configuration. By default, the script writes nothing to the pipeline.|
|`WhatIf`|Shows what would happen if the script runs. The checks still run and messages are still logged, but nothing in the directory is changed and no report is written.|
|`Confirm`|Prompts you for confirmation before each change and before writing the Excel report.|

## Examples
These examples use the folder made in [Protecting the configuration file and the report](#protecting-the-configuration-file-and-the-report).

### Example 1: Show what would happen
```powershell
ozo-ad-manage-directory-objects -Configuration "C:\Build\contoso.json" -WhatIf
```

Checks the configuration and shows every change that would be made, without making any.

### Example 2: Create the objects
```powershell
ozo-ad-manage-directory-objects -Configuration "C:\Build\contoso.json" -OutDir "C:\Build"
```

Reads `C:\Build\contoso.json`, creates the objects, and writes the report to `C:\Build`.

### Example 3: Return the entries that failed
```powershell
ozo-ad-manage-directory-objects -Configuration "C:\Build\contoso.json" -OutDir "C:\Build" -PassThru | Where-Object { $_.Success -eq $false }
```

Creates the objects and returns the entries that failed.

## Configuration file
The configuration is a JSON file that follows the [One Zero One Unified AD JSON Schema](https://onezeroone.dev/ozo-unified-ad-json-schema/). Save it as UTF-8, with or without a byte order mark. The script also reads the older ANSI encoding.

The script uses the sections in this table. Every section is optional, and the script ignores any others.

|Section|Keys|
|-------|----|
|`ADOrganizationalUnits`|List: `Name`, `Path`. List a parent OU before its children.|
|`ADComputers`|List: `ComputerName`, `Path`.|
|`ADContacts`|List: `FirstName` or `LastName` or both, `Path`; optional `EmailAddress`, `TelephoneNumber`.|
|`ADGroups`|List: `Name`, `Path`, `Scope` (0 domain local, 1 global, 2 universal); optional `Groups` (the groups to add this group to).|
|`ADGroupPolicyObjects`|List: `Name`; optional `Links` (the distinguished names of OUs to link it to).|
|`ADUsers`|List: `SamAccountName`, `GivenName` or `Surname` or both, `Password`, `Path`; optional `Title`, `Division`, `EmployeeID`, `Groups`, `PasswordNeverExpires`. See [Users and passwords](#users-and-passwords).|
|`ADUserDefaults`|Optional `PasswordNeverExpires`, for every new user without its own.|
|`ADDefaultObjectsOUs`|Optional `Users` and `Groups` (the distinguished names of OUs). See [Moving the default users and groups](#moving-the-default-users-and-groups).|

### The example file
[ozo-ad-manage-directory-objects-EXAMPLE.json](ozo-ad-manage-directory-objects-EXAMPLE.json) shows every section, for one IT department. It's an example of the format, not a model for a production domain.

It matches the [example for OZO AD Manage Delegations](https://github.com/onezeroone-dev/OZO-AD-Manage-Delegations#the-example-file). Run this one first; that one then grants the delegate groups their rights.

The example keeps the groups and accounts that hold rights apart from everyday ones:

- **The `Privileged` OU is for administrators only.** Its `Groups` OU holds the delegate groups and the local administrator groups; its `Accounts` OU holds the administrators' accounts. Delegate nothing on these OUs, and link no GPO there that a delegate can edit.
- **Administrators have two accounts:** an everyday one, which is only in a share group, and one whose name starts with `adm-`, which is only in the groups that hold rights.
- **The `Staging` OU, under `Workstations`, is for newly joined computers.** Move each one to its permanent OU afterwards.

Before you use it:

- Change `contoso.com`, and the names, to your own.
- Fill in every user's `Password`. They're empty on purpose; until you fill them in, each user fails with "The configuration entry has no Password".
- Decide whether you want `ADDefaultObjectsOUs`, and remove it if you don't.

### Users and passwords
**New users aren't asked to change their password when they first sign in,** so whoever wrote or read the configuration file still knows it. To make a user change it, run `Set-ADUser -Identity <SamAccountName> -ChangePasswordAtLogon $true` after the script. This isn't possible for a user whose password never expires.

**If Active Directory rejects a password,** for example because it's too short, the script removes the account that it just made and the entry fails. Correct the password and run the script again. This needs the right to delete users: if the account can't be removed, the message says that a disabled account was left, and you must delete it by hand before the next run, which would otherwise skip it as one that already exists.

**By default, passwords expire as the domain's policy says.** To change that for new users, set `PasswordNeverExpires` to `true` or `false`, without quotes. Any other value stops the script before it makes any change.

|User's own value|`ADUserDefaults` value|Result|
|----------------|----------------------|------|
|Present|Any|The user's own value|
|Absent|Present|The default value|
|Absent|Absent|Not set, so the password expires as the domain's policy says|

Passwords that never expire suit labs and service accounts, not people's accounts in production.

### Moving the default users and groups
> [!WARNING]
> `ADDefaultObjectsOUs` moves **every** user and group in the domain's Users container, including Administrator, krbtgt and Domain Admins. GPOs linked to the target OU then apply to Administrator. Try it in a lab first.
>
> AdminSDHolder, a Windows safeguard, protects Domain Admins and similar groups from delegated permissions, but not others, such as Group Policy Creator Owners and DnsAdmins. Don't delegate group permissions on this OU.

`Users` names the OU for the users and `Groups` names the OU for the groups. If either is missing, the script leaves those objects where they are. Unlike the other sections, this one changes objects that already exist. A move that fails is logged and makes the script exit with code 1, but it isn't listed in the report.

## Outputs
### Excel report
The script writes an Excel (.xlsx) report to `OutDir`, with one worksheet for each kind of object. Each row shows an object's name, whether it succeeded, and any messages. If the report can't be written, the result of every entry is logged instead.

Excel and ImportExcel can turn text that starts with an equals sign (`=`), a plus sign (`+`), a minus sign (`-`), an at sign (`@`), a tab or a carriage return into a formula or a number, so the script writes such text as plain text: the cell shows exactly the original text. Text that looks like a web address isn't turned into a link.

### Result objects
With `-PassThru`, the script also writes one `OZOADObjectResult` object to the pipeline for each entry, with the properties `ObjectType`, `Name`, `Success` and `Messages`.

### Exit codes
|Code|Meaning|
|----|-------|
|0|Every entry succeeded. An object that already exists counts as a success.|
|1|The configuration or the environment is invalid, an entry failed, a default object couldn't be moved, the report couldn't be written, or an unexpected error stopped the script.|

### Messages
Messages are written to the Windows Event Log:

- If the [One Zero One event provider](https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/blob/main/README.md) is installed, in *Applications and Services Logs > One Zero One > Operational*.
- Otherwise, in *Applications and Services Logs > Microsoft > Windows > PowerShell > Operational*, as event 4100.

In an interactive session, they're also written to the console.

## Notes
- The script creates objects in this order: OUs, computers, contacts, groups, GPOs and users. It then adds each new group to its parent groups and moves the default users and groups.
- All the Active Directory and Group Policy work in a run goes to one domain controller, so the script never waits for replication. Other domain controllers may take a while to show the new objects.
- An object that already exists isn't compared with the configuration or updated, and neither its groups nor its links are added.

## Running the tests
The unit tests need [Pester](https://pester.dev) 5.5 or later, but no domain and none of the modules above. The functions the script takes from the _OZO_ and _OZOStrings_ modules are read from their development copies, which must be cloned beside this repository (or in the folder named by the `OZO_DEV_MODULE_ROOT` environment variable); the tests never use copies installed from the PowerShell Gallery. One test file checks the real _ImportExcel_ module when it is installed, and is skipped when it isn't. Run them from a session that isn't elevated, in both editions of PowerShell:

```powershell
pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1
```

## Changelog
See the [change log](CHANGELOG.md). To report a security problem, see the [security policy](SECURITY.md).

## License
Copyright (C) 2025-2026 Andy Lievertz.

This script is free software, released under the [GNU General Public License, version 2 only (GPL-2.0-only)](LICENSE). It comes with no warranty, to the extent permitted by law; see sections 11 and 12 of the license.

## Trademarks
Active Directory, Excel, PowerShell and Windows are trademarks of the Microsoft group of companies. Claude and Claude Code are trademarks of Anthropic. This project isn't affiliated with, sponsored by or endorsed by either company; their names are used only to identify the software that the script works with or was built with.

## Acknowledgements
Special thanks to my employer, [Sonic Healthcare USA](https://sonichealthcareusa.com), who supports the growth of my PowerShell skillset and enables me to contribute portions of my work product to the PowerShell community.

This project was developed with Claude (Anthropic) through Claude Code, working as a consultant alongside the agents Pshelly (PowerShell code and tests), PaulBlart (security review), Commela (comments and documentation), Contesta (test audit) and Lawra (licensing review). The consultant and the agents are all Claude, run with different instructions. The maintainer, Andy Lievertz, directed and reviewed all of this work and remains responsible for it.
