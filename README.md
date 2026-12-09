# OZO AD Manage Directory Objects Installation and Usage
## Description
This script creates Active Directory contacts, computers, groups, [empty\] group policies, organizational units, and users based on a JSON configuration file.

## Prerequisites
This script requires Windows PowerShell 5.1 or later and the _ActiveDirectory_, _GroupPolicy_, _ImportExcel_ (7.8.10 or later), _OZO_ (1.9.1 or later) and _OZOLogger_ (1.2.1 or later) PowerShell modules. The ActiveDirectory and GroupPolicy modules are included with the [Remote Server Administration Tools](https://learn.microsoft.com/en-us/troubleshoot/windows-server/system-management-components/remote-server-administration-tools) installation. The remaining modules are published to [PowerShell Gallery](https://learn.microsoft.com/en-us/powershell/scripting/gallery/overview?view=powershell-5.1). Ensure your system is configured for this repository then execute the following in an _Administrator_ PowerShell:

```powershell
Install-Module ImportExcel,OZO,OZOLogger
```

## Installation
This script is published to [PowerShell Gallery](https://learn.microsoft.com/en-us/powershell/scripting/gallery/overview?view=powershell-5.1). Ensure your system is configured for this repository then execute the following in an _Administrator_ PowerShell:

```powershell
Install-Script ozo-ad-manage-directory-objects
```

## Usage
```powershell
ozo-ad-manage-directory-objects
    [-Configuration <String>]
    [-OutDir <String>]
    [-PassThru]
    [-WhatIf]
    [-Confirm]
```

## Parameters
|Parameter|Description|
|---------|-----------|
|`Configuration`|Path to the JSON configuration file. Defaults to `ozo-ad-manage-directory-objects.json` in the same directory as the script.|
|`OutDir`|Directory for the Excel results report. Defaults to the current directory.|
|`PassThru`|Writes one result object (`ObjectType`, `Name`, `Success`, `Messages`) to the pipeline for each entry in the configuration.|
|`WhatIf`|Shows what would happen. The checks still run, but nothing is changed and no report is written.|
|`Confirm`|Prompts before each change and before writing the report.|

## Exit Codes
|Code|Meaning|
|----|-------|
|0|Every entry succeeded. An object that already exists counts as a success.|
|1|The configuration or environment is invalid, an entry failed, a default object could not be moved, or the report could not be written.|

## JSON Configuration Definition
This script leverages the [One Zero One Unified AD JSON Schema](https://onezeroone.dev/ozo-unified-ad-json-schema/). The elements of the schema used by this script are as follows. Please also see [ozo-ad-manage-directory-objects-EXAMPLE.json](https://github.com/onezeroone-dev/OZO-AD-Manage-Directory-Objects/blob/main/ozo-ad-manage-directory-objects-EXAMPLE.json). Every section is optional. Objects that already exist are skipped.

|Section|Keys|
|-------|----|
|`ADOrganizationalUnits`|List: `Name`, `Path`. List a parent OU before its children.|
|`ADComputers`|List: `ComputerName`, `Path`.|
|`ADContacts`|List: `FirstName` and/or `LastName`, `Path`; optional `EmailAddress`, `TelephoneNumber`.|
|`ADGroups`|List: `Name`, `Path`, `Scope` (0 domain local, 1 global, 2 universal); optional `Groups` (the groups to add this group to).|
|`ADGroupPolicyObjects`|List: `Name`; optional `Links` (distinguished names of OUs).|
|`ADUsers`|List: `SamAccountName`, `GivenName` and/or `Surname`, `Password`, `Path`; optional `Title`, `Division`, `EmployeeID`, `Groups`, `PasswordNeverExpires`.|
|`ADUserDefaults`|Optional `PasswordNeverExpires`, for every user without its own.|
|`ADDefaultObjectsOUs`|Optional `Users` and `Groups`: the distinguished names of the OUs to move the users and groups in the domain's Users container to.|

`PasswordNeverExpires` must be `true` or `false`, without quotes; anything else fails before any change is made. It applies only to users that the script creates:

|User's own value|`ADUserDefaults` value|Result|
|----------------|----------------------|------|
|Present|Any|The user's own value|
|Absent|Present|The default value|
|Absent|Absent|Not set, so passwords expire as the domain's policy says|

Passwords that never expire suit labs and service accounts, not people's accounts in production.

## Examples
```powershell
ozo-ad-manage-directory-objects -Configuration (Join-Path -Path $Env:USERPROFILE -ChildPath "Downloads\ozo-ad-manage-directory-objects.json")
```

## Logging
Messages as written to the Windows Event Viewer [_One Zero One_](https://github.com/onezeroone-dev/OZO-Windows-Event-Log-Provider-Setup/blob/main/README.md) provider when available. Otherwise, messages are written to the _Microsoft-Windows-PowerShell_ provider with event ID 4100.

## Testing
The unit tests need [Pester](https://pester.dev) 5.5 or later, but no domain and none of the modules above. Run them from a session that isn't elevated, in both editions of PowerShell:

```powershell
pwsh -NoProfile -File .\Tests\Invoke-UnitTests.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Invoke-UnitTests.ps1
```

## License
Copyright (C) 2025-2026 Andy Lievertz. This script is licensed under the [GNU General Public License, version 2 only (GPL-2.0-only)](LICENSE).

## Notes
Run this script with a user that has rights to create organizational units, computers, contacts, groups, Group Policy objects, and users in the Active Directory domain.

## Acknowledgements
Special thanks to my employer, [Sonic Healthcare USA](https://sonichealthcareusa.com), who supports the growth of my PowerShell skillset and enables me to contribute portions of my work product to the PowerShell community.
