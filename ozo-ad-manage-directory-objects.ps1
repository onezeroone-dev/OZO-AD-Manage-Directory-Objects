#Requires -Version 5.1
#Requires -Modules ActiveDirectory,GroupPolicy,@{ModuleName="ImportExcel";ModuleVersion="7.8.10"},@{ModuleName="OZO";ModuleVersion="1.9.1"},@{ModuleName="OZOLogger";ModuleVersion="1.2.1"}

<#PSScriptInfo
    .VERSION 1.0.0
    .GUID 87eaa283-5e8b-4265-a025-ce1f5791491b
    .AUTHOR Andy Lievertz <alievertz@onezeroone.dev>
    .COMPANYNAME One Zero One
    .COPYRIGHT Copyright (C) 2025-2026 Andy Lievertz. Released under the GNU General Public License, version 2 only (GPL-2.0-only).
    .TAGS
    .LICENSEURI https://github.com/onezeroone-dev/OZO-AD-Manage-Directory-Objects/blob/main/LICENSE
    .PROJECTURI https://github.com/onezeroone-dev/OZO-AD-Manage-Directory-Objects
    .ICONURI
    .EXTERNALMODULEDEPENDENCIES ActiveDirectory,GroupPolicy
    .REQUIREDSCRIPTS
    .EXTERNALSCRIPTDEPENDENCIES
    .RELEASENOTES https://github.com/onezeroone-dev/OZO-AD-Manage-Directory-Objects/blob/main/CHANGELOG.md
    .PRIVATEDATA
#>

<#
    .SYNOPSIS
    Creates Active Directory objects from a JSON configuration file.
    .DESCRIPTION
    The ozo-ad-manage-directory-objects script reads a JSON configuration file and creates the organizational units, computers, contacts, groups, empty Group Policy objects and users that it defines, in that order. It then adds each group that it created to its parent groups, and moves the users and groups in the domain's Users container to the organizational units named in ADDefaultObjectsOUs, if any. It is designed for a new, empty directory: an object that already exists is skipped and never changed.

    By default, the passwords of the users that the script creates expire as the domain's policy says. Set PasswordNeverExpires to true or false in the configuration's ADUserDefaults object to choose for every new user, or in an ADUsers entry to choose for that user; the user's own value wins. Passwords that never expire suit labs and service accounts, not people's accounts in production.

    Each entry in the configuration becomes one row in an Excel (.xlsx) report that has one worksheet for each kind of object and shows each object's name, whether it succeeded, and any messages. One entry that fails doesn't stop the others. The script exits with code 1 if the configuration or the environment is invalid, any entry fails, a default object can't be moved, or the report can't be written. An object that already exists isn't a failure.
    .PARAMETER Configuration
    Specifies the path to the JSON configuration file. The default is ozo-ad-manage-directory-objects.json in the script's folder.
    .PARAMETER OutDir
    Specifies the folder for the Excel report. The default is the current location.
    .PARAMETER PassThru
    Writes one result object to the pipeline for each entry in the configuration. By default, the script writes nothing to the pipeline.
    .PARAMETER WhatIf
    Shows what would happen if the script runs. The checks still run and messages are still logged, but nothing in the directory is changed and no report is written.
    .PARAMETER Confirm
    Prompts you for confirmation before each change and before writing the Excel report.
    .EXAMPLE
    ozo-ad-manage-directory-objects
    Reads ozo-ad-manage-directory-objects.json from the script's folder, creates the objects, and writes the report to the current location.
    .EXAMPLE
    ozo-ad-manage-directory-objects -Configuration "C:\Build\contoso.json" -OutDir "C:\Build"
    Reads C:\Build\contoso.json, creates the objects, and writes the report to C:\Build.
    .EXAMPLE
    ozo-ad-manage-directory-objects -Configuration "C:\Build\contoso.json" -WhatIf
    Checks the configuration and shows every change that would be made, without making any.
    .EXAMPLE
    ozo-ad-manage-directory-objects -Configuration "C:\Build\contoso.json" -PassThru | Where-Object { $_.Success -eq $false }
    Creates the objects and returns the entries that failed.
    .INPUTS
    None. You can't pipe objects to this script.
    .OUTPUTS
    None by default. With PassThru, one OZOADObjectResult object for each entry in the configuration, with the properties ObjectType, Name, Success and Messages.
    .LINK
    https://github.com/onezeroone-dev/OZO-AD-Manage-Directory-Objects/blob/main/README.md
    .NOTES
    Requires the ActiveDirectory and GroupPolicy modules, which are part of the Remote Server Administration Tools, and the ImportExcel (7.8.10 or later), OZO (1.9.1 or later) and OZOLogger (1.2.1 or later) modules. Run it as a user with rights to create these objects in the domain.

    The configuration file holds passwords as plain text. Protect it, and delete it when it's no longer needed. The script never writes a password to its log, messages or report.

    Messages are written through OZOLogger to the Windows Event Log: to Applications and Services Logs > One Zero One > Operational when the One Zero One event provider is installed, and otherwise to Applications and Services Logs > Microsoft > Windows > PowerShell > Operational as event 4100. In an interactive session they're also written to the console. Writing to the event log doesn't support -WhatIf, so messages are logged even with -WhatIf.

    Copyright (C) 2025-2026 Andy Lievertz. SPDX-License-Identifier: GPL-2.0-only. This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License version 2 as published by the Free Software Foundation. It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See https://www.gnu.org/licenses/old-licenses/gpl-2.0.html for details.
#>

# Parameters; Configuration has no default here because Windows PowerShell 5.1 doesn't set $PSScriptRoot this early when the script is run with -File
[CmdletBinding(SupportsShouldProcess=$true)]
Param (
    [Parameter(Mandatory=$false,HelpMessage="Specifies the path to the JSON configuration file.")][ValidateNotNullOrEmpty()][String]$Configuration,
    [Parameter(Mandatory=$false,HelpMessage="Specifies the folder for the Excel report.")][ValidateNotNullOrEmpty()][String]$OutDir = (Get-Location),
    [Parameter(Mandatory=$false,HelpMessage="Writes one result object to the pipeline for each entry in the configuration.")][Switch]$PassThru
)

# Use strict mode to catch uninitialized variables and missing properties
Set-StrictMode -Version Latest

# CLASSES
# OZOADObject class; the base of the classes that each manage one entry in the configuration
Class OZOADObject {
    # PROPERTIES: Booleans; Pending is true when the object was created, or would be with -WhatIf
    [Boolean] $Success = $true
    [Boolean] $Pending = $false
    # PROPERTIES: Strings
    [String] $ObjectType = $null
    [String] $Name       = $null
    # PROPERTIES: String Lists
    [System.Collections.Generic.List[String]] $Messages = @()
    # PROPERTIES: Hidden PSCmdlets
    Hidden [System.Management.Automation.PSCmdlet] $ScriptCmdlet = $null
    # PROPERTIES: Hidden Hashtables
    Hidden [Hashtable] $Parameters = @{}
    # METHODS: Constructor method
    OZOADObject([String]$ObjectType,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) {
        # Set properties; ScriptCmdlet is the script's own $PSCmdlet, so methods can honour -WhatIf and -Confirm
        $this.ObjectType   = $ObjectType
        $this.ScriptCmdlet = $ScriptCmdlet
    }
    # METHODS: GetValue method; returns the value of a key, or null if the key is missing, because strict mode throws on a missing property
    Static [Object] GetValue([Object]$Entry,[String]$Key) {
        # Determine if the entry is null
        If ($null -eq $Entry) {
            # Entry is null; return
            return $null
        }
        # Get the property
        $Property = $Entry.PSObject.Properties[$Key]
        # Determine if the property is missing
        If ($null -eq $Property) {
            # Property is missing; return
            return $null
        }
        # Return
        return $Property.Value
    }
    # METHODS: GetList method; returns the values of a key as strings, leaving out empty ones
    Static [String[]] GetList([Object]$Entry,[String]$Key) {
        # Return
        return [String[]]@(@([OZOADObject]::GetValue($Entry,$Key)) | Where-Object { [String]::IsNullOrWhiteSpace($_) -eq $false } | ForEach-Object { [String]$_ })
    }
    # METHODS: IsNotFound method; compares the type by name, because the type itself only exists where the ActiveDirectory module is loaded
    Static [Boolean] IsNotFound([System.Management.Automation.ErrorRecord]$ErrorRecord) {
        # Return
        return ($ErrorRecord.Exception.GetType().FullName -eq "Microsoft.ActiveDirectory.Management.ADIdentityNotFoundException")
    }
    # METHODS: Fail method
    Hidden [Void] Fail([String]$Message) {
        # Add the message and set Success
        $this.Messages.Add($Message)
        $this.Success = $false
    }
    # METHODS: HasKeys method
    Hidden [Boolean] HasKeys([Object]$Entry,[String[]]$Keys) {
        # Control variable
        [Boolean] $Return = $true
        # Iterate over the required keys
        ForEach ($Key in $Keys) {
            # Determine if this key is missing or empty
            If ([String]::IsNullOrEmpty([OZOADObject]::GetValue($Entry,$Key)) -eq $true) {
                # Key is missing or empty; fail
                $this.Fail("The configuration entry has no " + $Key)
                $Return = $false
            }
        }
        # Return
        return $Return
    }
    # METHODS: Approve method; returns Approved, WhatIf or Declined
    Hidden [String] Approve([String]$Target,[String]$Action) {
        # Local variables
        [System.Management.Automation.ShouldProcessReason] $Reason = [System.Management.Automation.ShouldProcessReason]::None
        [String] $Description = ('Performing the operation "' + $Action + '" on target "' + $Target + '".')
        # Determine if ShouldProcess allows the change; ShouldProcess honours -WhatIf and -Confirm
        If ($this.ScriptCmdlet.ShouldProcess($Description,$Description,"Confirm",[ref]$Reason) -eq $true) {
            # Change is allowed; return
            return "Approved"
        # ElseIf determine if the change was refused because of -WhatIf
        } ElseIf ($Reason -eq [System.Management.Automation.ShouldProcessReason]::WhatIf) {
            # Script is running with -WhatIf; return
            return "WhatIf"
        }
        # The operator declined the change; return
        return "Declined"
    }
    # METHODS: Exists method; each class overrides it
    Hidden [Boolean] Exists() {
        throw "Not implemented."
    }
    # METHODS: Create method; each class overrides it
    Hidden [Void] Create() {
        throw "Not implemented."
    }
    # METHODS: Manage method; creates the object if it doesn't exist
    Hidden [Void] Manage([String]$Target) {
        # Try to find the object
        Try {
            # Determine if the object already exists
            If ($this.Exists() -eq $true) {
                # Object already exists; skip
                $this.Messages.Add($this.ObjectType + " already exists; skipping")
                return
            }
            # Success; object does not exist
        } Catch {
            # Failure; determine if the error is anything other than not found, because only that means the object can be created
            If ([OZOADObject]::IsNotFound($_) -eq $false) {
                # Lookup failed
                $this.Fail($this.ObjectType + " lookup failed with error " + $_.Exception.Message)
                return
            }
        }
        # Switch on whether the change is approved
        Switch ($this.Approve($Target,("Create " + $this.ObjectType))) {
            "Approved" {
                # Try to create the object
                Try {
                    $this.Create()
                    # Success
                    $this.Pending = $true
                } Catch {
                    # Failure
                    $this.Fail($this.ObjectType + " creation failed with error " + $_.Exception.Message)
                }
            }
            "WhatIf" {
                # Script is running with -WhatIf
                $this.Messages.Add($this.ObjectType + " would be created")
                $this.Pending = $true
            }
            "Declined" {
                # Operator declined
                $this.Messages.Add($this.ObjectType + " creation declined")
            }
        }
    }
    # METHODS: AddToGroup method
    Hidden [Void] AddToGroup([String]$Group,[String]$Member,[String]$FailureMessage) {
        # Switch on whether the change is approved
        Switch ($this.Approve(("group " + $Group),("Add member " + $Member))) {
            "Approved" {
                # Try to add the member to the group
                Try {
                    Add-ADGroupMember -Identity $Group -Members $Member -Confirm:$false -ErrorAction Stop
                    # Success
                } Catch {
                    # Failure
                    $this.Fail($FailureMessage + $_.Exception.Message)
                }
            }
            "WhatIf" {
                # Script is running with -WhatIf
                $this.Messages.Add("Would be added to the " + $Group + " group")
            }
            "Declined" {
                # Operator declined
                $this.Messages.Add("Adding to the " + $Group + " group declined")
            }
        }
    }
}

# OZOADOU class
Class OZOADOU : OZOADObject {
    # METHODS: Constructor method
    OZOADOU([Object]$adOU,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("Organizational Unit",$ScriptCmdlet) {
        # Set properties; Name is the distinguished name, so the special characters in the OU's own name are escaped
        $this.Name = ("OU=" + [OZOADOU]::EscapeName([OZOADObject]::GetValue($adOU,"Name")) + "," + [OZOADObject]::GetValue($adOU,"Path"))
        # Determine if the entry has the required keys
        If ($this.HasKeys($adOU,@("Name","Path")) -eq $true) {
            # Entry has the required keys; define parameters and manage the OU
            $this.Parameters = @{
                Name = $adOU.Name
                Path = $adOU.Path
            }
            $this.Manage($this.Name)
        }
    }
    # METHODS: EscapeName method; escapes a name for use in a distinguished name (RFC 4514)
    Static [String] EscapeName([String]$Text) {
        # Escape the special characters, then a leading space or number sign, then a trailing space
        return ((($Text -replace '([,+"\\<>;=])','\$1') -replace '^([ #])','\$1') -replace '(?<!\\) $','\ ')
    }
    # METHODS: Exists method
    Hidden [Boolean] Exists() {
        # Return; Get-ADOrganizationalUnit throws if the OU doesn't exist
        return ($null -ne (Get-ADOrganizationalUnit -Identity $this.Name -ErrorAction Stop))
    }
    # METHODS: Create method
    Hidden [Void] Create() {
        # Local variables; only a variable can be splatted
        $Splat = $this.Parameters
        New-ADOrganizationalUnit @Splat -Confirm:$false -ErrorAction Stop
    }
}

# OZOADComputer class
Class OZOADComputer : OZOADObject {
    # METHODS: Constructor method
    OZOADComputer([Object]$adComputer,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("Computer",$ScriptCmdlet) {
        # Set properties
        $this.Name = [OZOADObject]::GetValue($adComputer,"ComputerName")
        # Determine if the entry has the required keys
        If ($this.HasKeys($adComputer,@("ComputerName","Path")) -eq $true) {
            # Entry has the required keys; define parameters and manage the computer
            $this.Parameters = @{
                DisplayName = $adComputer.ComputerName
                Enabled     = $true
                Name        = $adComputer.ComputerName
                Path        = $adComputer.Path
            }
            $this.Manage($this.Name)
        }
    }
    # METHODS: Exists method
    Hidden [Boolean] Exists() {
        # Return; Get-ADComputer throws if the computer doesn't exist
        return ($null -ne (Get-ADComputer -Identity $this.Name -ErrorAction Stop))
    }
    # METHODS: Create method
    Hidden [Void] Create() {
        # Local variables; only a variable can be splatted
        $Splat = $this.Parameters
        New-ADComputer @Splat -Confirm:$false -ErrorAction Stop
    }
}

# OZOADContact class
Class OZOADContact : OZOADObject {
    # METHODS: Constructor method
    OZOADContact([Object]$adContact,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("Contact",$ScriptCmdlet) {
        # Set properties
        $this.Name = (@([OZOADObject]::GetValue($adContact,"FirstName"),[OZOADObject]::GetValue($adContact,"LastName")) | Where-Object { [String]::IsNullOrEmpty($_) -eq $false }) -Join " "
        # Determine if the entry has no name
        If ([String]::IsNullOrEmpty($this.Name) -eq $true) {
            # Entry has no name; fail
            $this.Fail("The configuration entry has no FirstName or LastName")
        # ElseIf determine if the entry has the required key
        } ElseIf ($this.HasKeys($adContact,@("Path")) -eq $true) {
            # Entry has the required key; define parameters
            $OtherAttributes = @{ DisplayName = $this.Name }
            # Iterate over the optional attributes
            ForEach ($Pair in @(@{ Attribute = "Mail"; Key = "EmailAddress" },@{ Attribute = "TelephoneNumber"; Key = "TelephoneNumber" })) {
                # Determine if the entry has this attribute
                If ([String]::IsNullOrEmpty([OZOADObject]::GetValue($adContact,$Pair.Key)) -eq $false) {
                    # Entry has this attribute; add it
                    $OtherAttributes[$Pair.Attribute] = [String][OZOADObject]::GetValue($adContact,$Pair.Key)
                }
            }
            $this.Parameters = @{
                Name            = $this.Name
                Type            = "contact"
                Path            = $adContact.Path
                OtherAttributes = $OtherAttributes
            }
            # Manage the contact
            $this.Manage($this.Name)
        }
    }
    # METHODS: Exists method
    Hidden [Boolean] Exists() {
        # Escape the name for use in an LDAP filter (RFC 4515); the backslash goes first
        [String] $Escaped = $this.Name.Replace('\','\5c').Replace('*','\2a').Replace('(','\28').Replace(')','\29')
        # Return
        return (@(Get-ADObject -LDAPFilter ("(&(objectClass=contact)(name=" + $Escaped + "))") -ErrorAction Stop).Count -gt 0)
    }
    # METHODS: Create method
    Hidden [Void] Create() {
        # Local variables; only a variable can be splatted
        $Splat = $this.Parameters
        New-ADObject @Splat -Confirm:$false -ErrorAction Stop
    }
}

# OZOADGroup class
Class OZOADGroup : OZOADObject {
    # PROPERTIES: String Arrays
    [String[]] $ParentGroups = @()
    # METHODS: Constructor method
    OZOADGroup([Object]$adGroup,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("Group",$ScriptCmdlet) {
        # Set properties
        $this.Name         = [OZOADObject]::GetValue($adGroup,"Name")
        $this.ParentGroups = [OZOADObject]::GetList($adGroup,"Groups")
        # Determine if the entry has the required keys
        If ($this.HasKeys($adGroup,@("Name","Path","Scope")) -eq $true) {
            # Entry has the required keys; define parameters and manage the group
            $this.Parameters = @{
                Name       = $adGroup.Name
                Path       = $adGroup.Path
                GroupScope = $adGroup.Scope
            }
            $this.Manage($this.Name)
        }
    }
    # METHODS: Exists method
    Hidden [Boolean] Exists() {
        # Return; Get-ADGroup throws if the group doesn't exist
        return ($null -ne (Get-ADGroup -Identity $this.Name -ErrorAction Stop))
    }
    # METHODS: Create method
    Hidden [Void] Create() {
        # Local variables; only a variable can be splatted
        $Splat = $this.Parameters
        New-ADGroup @Splat -Confirm:$false -ErrorAction Stop
    }
    # METHODS: AddToParentGroups method; OZOMain calls it once every group has been created
    [Void] AddToParentGroups() {
        # Iterate over the parent groups
        ForEach ($ParentGroup in $this.ParentGroups) {
            # Add the group to this parent group
            $this.AddToGroup($ParentGroup,$this.Name,("Adding to parent group " + $ParentGroup + " failed with "))
        }
    }
}

# OZOADGPO class
Class OZOADGPO : OZOADObject {
    # METHODS: Constructor method
    OZOADGPO([Object]$adGPO,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("Group Policy Object",$ScriptCmdlet) {
        # Set properties
        $this.Name = [OZOADObject]::GetValue($adGPO,"Name")
        # Determine if the entry has the required key
        If ($this.HasKeys($adGPO,@("Name")) -eq $true) {
            # Entry has the required key; manage the GPO
            $this.Manage($this.Name)
            # Determine if the GPO was created, or would be
            If ($this.Pending -eq $true) {
                # GPO was created, or would be; iterate over the links
                ForEach ($OU in [OZOADObject]::GetList($adGPO,"Links")) {
                    # Link the GPO to this OU
                    $this.LinkTo($OU)
                }
            }
        }
    }
    # METHODS: Exists method
    Hidden [Boolean] Exists() {
        # Return; list every GPO, because Get-GPO -Name throws the same type of error for a missing GPO as for other problems
        return (@(Get-GPO -All -ErrorAction Stop | Where-Object { $_.DisplayName -eq $this.Name }).Count -gt 0)
    }
    # METHODS: Create method
    Hidden [Void] Create() {
        New-GPO -Name $this.Name -Confirm:$false -ErrorAction Stop | Out-Null
    }
    # METHODS: LinkTo method
    Hidden [Void] LinkTo([String]$OU) {
        # Switch on whether the change is approved
        Switch ($this.Approve($OU,("Link Group Policy Object " + $this.Name))) {
            "Approved" {
                # Try to link the GPO to the OU
                Try {
                    New-GPLink -Name $this.Name -Target $OU -Confirm:$false -ErrorAction Stop | Out-Null
                    # Success
                } Catch {
                    # Failure
                    $this.Fail("Linking GPO to " + $OU + " failed with error " + $_.Exception.Message)
                }
            }
            "WhatIf" {
                # Script is running with -WhatIf
                $this.Messages.Add("Would be linked to " + $OU)
            }
            "Declined" {
                # Operator declined
                $this.Messages.Add("Linking to " + $OU + " declined")
            }
        }
    }
}

# OZOADUser class
Class OZOADUser : OZOADObject {
    # METHODS: Constructor method; NeverExpires is true, false, or null to leave it to the domain
    OZOADUser([Object]$adUser,[String]$DNSRoot,[Object]$NeverExpires,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("User",$ScriptCmdlet) {
        # Set properties
        $this.Name = (@([OZOADObject]::GetValue($adUser,"GivenName"),[OZOADObject]::GetValue($adUser,"Surname")) | Where-Object { [String]::IsNullOrEmpty($_) -eq $false }) -Join " "
        # Determine if the entry has no name
        If ([String]::IsNullOrEmpty($this.Name) -eq $true) {
            # Entry has no name; fail
            $this.Fail("The configuration entry has no GivenName or Surname")
        # ElseIf determine if the entry has the required keys
        } ElseIf ($this.HasKeys($adUser,@("SamAccountName","Password","Path")) -eq $true) {
            # Entry has the required keys; determine if the password is neither text nor a whole number
            If ($adUser.Password -IsNot [String] -And $adUser.Password -IsNot [Int32] -And $adUser.Password -IsNot [Int64]) {
                # Password is not usable, for example because PowerShell 7 read it as a date; fail, without showing it
                $this.Fail("The configuration entry's Password isn't text")
            } Else {
                # Password is usable; define parameters
                $this.Parameters = @{
                    Name              = $this.Name
                    DisplayName       = $this.Name
                    SamAccountName    = $adUser.SamAccountName
                    UserPrincipalName = ([String]$adUser.SamAccountName + "@" + $DNSRoot)
                    AccountPassword   = [OZOADUser]::ProtectPassword($adUser.Password)
                    Enabled           = $true
                    Path              = $adUser.Path
                }
                # Iterate over the optional attributes
                ForEach ($Key in @("GivenName","Surname","Title","Division","EmployeeID")) {
                    # Determine if the entry has this attribute
                    If ([String]::IsNullOrEmpty([OZOADObject]::GetValue($adUser,$Key)) -eq $false) {
                        # Entry has this attribute; add it
                        $this.Parameters[$Key] = [String][OZOADObject]::GetValue($adUser,$Key)
                    }
                }
                # Determine if the configuration says whether the password expires
                If ($null -ne $NeverExpires) {
                    # Configuration says whether the password expires; add it
                    $this.Parameters["PasswordNeverExpires"] = [Boolean]$NeverExpires
                }
                # Manage the user
                $this.Manage($adUser.SamAccountName)
                # Determine if the user was created, or would be
                If ($this.Pending -eq $true) {
                    # User was created, or would be; iterate over the groups
                    ForEach ($adGroup in [OZOADObject]::GetList($adUser,"Groups")) {
                        # Add the user to this group
                        $this.AddToGroup($adGroup,$adUser.SamAccountName,("Adding user to the " + $adGroup + " group failed with error "))
                    }
                }
            }
        }
    }
    # METHODS: ProtectPassword method; builds the SecureString directly, because PowerShell's module logging would record the text given to ConvertTo-SecureString
    Static [System.Security.SecureString] ProtectPassword([String]$Text) {
        # Control variable
        [System.Security.SecureString] $Return = [System.Security.SecureString]::new()
        # Iterate over the characters
        ForEach ($Character in $Text.ToCharArray()) {
            # Add this character
            $Return.AppendChar($Character)
        }
        # Return
        return $Return
    }
    # METHODS: Exists method
    Hidden [Boolean] Exists() {
        # Return; Get-ADUser throws if the user doesn't exist
        return ($null -ne (Get-ADUser -Identity $this.Parameters["SamAccountName"] -ErrorAction Stop))
    }
    # METHODS: Create method
    Hidden [Void] Create() {
        # Local variables; only a variable can be splatted
        $Splat = $this.Parameters
        New-ADUser @Splat -Confirm:$false -ErrorAction Stop
    }
}

# OZOMain class
Class OZOMain {
    # PROPERTIES: Booleans
    [Boolean] $Success = $true
    # PROPERTIES: Strings
    [String] $jsonPath  = $null
    [String] $outDir    = $null
    [String] $excelPath = $null
    # PROPERTIES: PSCustomObjects
    [PSCustomObject] $adDomain  = $null
    [PSCustomObject] $Json      = $null
    [PSCustomObject] $ozoLogger = $null
    # PROPERTIES: OZOADObject Lists
    [System.Collections.Generic.List[OZOADObject]] $adOUs       = @()
    [System.Collections.Generic.List[OZOADObject]] $adComputers = @()
    [System.Collections.Generic.List[OZOADObject]] $adContacts  = @()
    [System.Collections.Generic.List[OZOADObject]] $adGroups    = @()
    [System.Collections.Generic.List[OZOADObject]] $adGPOs      = @()
    [System.Collections.Generic.List[OZOADObject]] $adUsers     = @()
    # PROPERTIES: Hidden PSCmdlets
    Hidden [System.Management.Automation.PSCmdlet] $ScriptCmdlet = $null
    # METHODS: Constructor method
    OZOMain([String]$Configuration,[String]$OutDir,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) {
        # Set properties; ScriptCmdlet is the script's own $PSCmdlet, so methods can honour -WhatIf and -Confirm
        $this.ozoLogger    = (New-OZOLogger)
        $this.jsonPath     = $Configuration
        $this.outDir       = $OutDir
        $this.ScriptCmdlet = $ScriptCmdlet
        # Log a process start message
        $this.ozoLogger.Write("Starting process.","Information")
        # Check the configuration and the environment; both checks run, so the operator sees every problem at once
        [Boolean] $validConfiguration = $this.ValidateConfiguration()
        [Boolean] $validEnvironment   = $this.ValidateEnvironment()
        # Determine if the configuration and the environment are valid
        If ($validConfiguration -eq $true -And $validEnvironment -eq $true) {
            # Configuration and environment are valid; manage the objects and report
            $this.ManageObjects()
            $this.NestGroups()
            $this.ManageDefaultObjects()
            $this.Report()
        } Else {
            # Configuration or environment is invalid; set Success
            $this.Success = $false
        }
        # Determine if the process succeeded
        If ($this.Success -eq $true) {
            # Process succeeded; log a process end message
            $this.ozoLogger.Write("Process complete.","Information")
        } Else {
            # Process failed; log a process end message
            $this.ozoLogger.Write("Process complete with errors.","Warning")
        }
    }
    # METHODS: ValidateConfiguration method
    Hidden [Boolean] ValidateConfiguration() {
        # Control variable
        [Boolean] $Return = $true
        # Determine if the JSON path is not an existing file
        If ((Test-Path -LiteralPath $this.jsonPath -PathType Leaf) -eq $false) {
            # JSON path is not an existing file; log an error and return
            $this.ozoLogger.Write(("Could not read configuration file " + $this.jsonPath + "."),"Error")
            return $false
        }
        # JSON path is an existing file; try to read and parse it
        Try {
            $this.Json = (Get-Content -LiteralPath $this.jsonPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop)
            # Success; determine if the JSON is not an object
            If ($this.Json -IsNot [System.Management.Automation.PSCustomObject]) {
                # JSON is not an object
                throw "The configuration isn't a JSON object."
            }
        } Catch {
            # Failure; log an error and return, leaving out the exception's message because it can quote the file, passwords included
            $this.ozoLogger.Write(("Invalid JSON in " + $this.jsonPath + "."),"Error")
            return $false
        }
        # Determine if ADUserDefaults exists and is not an object
        If ($null -ne $this.Json.PSObject.Properties["ADUserDefaults"] -And $this.Json.ADUserDefaults -IsNot [System.Management.Automation.PSCustomObject]) {
            # ADUserDefaults is not an object; log an error
            $this.ozoLogger.Write("ADUserDefaults must be a JSON object.","Error")
            $Return = $false
        # ElseIf determine if its PasswordNeverExpires is invalid
        } ElseIf ($this.ValidatePasswordNeverExpires([OZOADObject]::GetValue($this.Json,"ADUserDefaults"),"ADUserDefaults") -eq $false) {
            # PasswordNeverExpires is invalid; the method logged an error
            $Return = $false
        }
        # Iterate over the users
        ForEach ($adUser in $this.GetEntries("ADUsers")) {
            # Determine if this user's PasswordNeverExpires is invalid
            If ($this.ValidatePasswordNeverExpires($adUser,("user " + [OZOADObject]::GetValue($adUser,"SamAccountName"))) -eq $false) {
                # PasswordNeverExpires is invalid; the method logged an error
                $Return = $false
            }
        }
        # Return
        return $Return
    }
    # METHODS: ValidatePasswordNeverExpires method; a key that's present must be true or false, so a typo can't silently choose either
    Hidden [Boolean] ValidatePasswordNeverExpires([Object]$Entry,[String]$Label) {
        # Determine if the key is present and not a boolean
        If ($null -ne $Entry -And $null -ne $Entry.PSObject.Properties["PasswordNeverExpires"] -And $Entry.PasswordNeverExpires -IsNot [Boolean]) {
            # Key is present and not a boolean; log an error
            $this.ozoLogger.Write(("PasswordNeverExpires for " + $Label + " must be true or false, without quotes."),"Error")
            return $false
        }
        # Return
        return $true
    }
    # METHODS: ValidateEnvironment method
    Hidden [Boolean] ValidateEnvironment() {
        # Control variable
        [Boolean] $Return = $true
        # Try to resolve the output directory to a file system path, so relative paths and PowerShell drives work with Export-Excel
        Try {
            [System.Management.Automation.PathInfo] $PathInfo = (Resolve-Path -LiteralPath $this.outDir -ErrorAction Stop)
            # Success; determine if the path is not a file system directory
            If ($PathInfo.Provider.Name -ne "FileSystem" -Or (Test-Path -LiteralPath $PathInfo.ProviderPath -PathType Container) -eq $false) {
                # Path is not a file system directory
                throw "Not a file system directory."
            }
            # Path is a file system directory; set the properties
            $this.outDir    = $PathInfo.ProviderPath
            $this.excelPath = (Join-Path -Path $this.outDir -ChildPath ((Get-OZO8601Date -Time) + "-ozo-ad-manage-directory-objects.xlsx"))
        } Catch {
            # Failure; log an error
            $this.ozoLogger.Write(("Output directory " + $this.outDir + " is invalid or inaccessible."),"Error")
            $Return = $false
        }
        # Try to get the domain information
        Try {
            $this.adDomain = (Get-ADDomain -ErrorAction Stop)
            # Success
        } Catch {
            # Failure; log an error
            $this.ozoLogger.Write(("Failed to get AD domain information with error " + $_.Exception.Message),"Error")
            $Return = $false
        }
        # Return
        return $Return
    }
    # METHODS: GetEntries method; returns the entries in a section of the configuration, or none if the section is missing
    Hidden [Object[]] GetEntries([String]$Section) {
        # Get the section
        $Entries = [OZOADObject]::GetValue($this.Json,$Section)
        # Determine if the section is missing
        If ($null -eq $Entries) {
            # Section is missing; return
            return @()
        }
        # Return
        return @($Entries)
    }
    # METHODS: GetPasswordNeverExpires method; returns the user's own value, or else the default, or else null
    Hidden [Object] GetPasswordNeverExpires([Object]$adUser) {
        # Get the user's own value
        $Value = [OZOADObject]::GetValue($adUser,"PasswordNeverExpires")
        # Determine if the user has no value
        If ($null -eq $Value) {
            # User has no value; get the default
            $Value = [OZOADObject]::GetValue([OZOADObject]::GetValue($this.Json,"ADUserDefaults"),"PasswordNeverExpires")
        }
        # Return
        return $Value
    }
    # METHODS: ManageObjects method
    Hidden [Void] ManageObjects() {
        # Iterate over the JSON OU objects
        ForEach ($adOU in $this.GetEntries("ADOrganizationalUnits")) {
            # Add an OZOADOU object to the adOUs list
            $this.adOUs.Add(([OZOADOU]::new($adOU,$this.ScriptCmdlet)))
        }
        # Iterate over the JSON computer objects
        ForEach ($adComputer in $this.GetEntries("ADComputers")) {
            # Add an OZOADComputer object to the adComputers list
            $this.adComputers.Add(([OZOADComputer]::new($adComputer,$this.ScriptCmdlet)))
        }
        # Iterate over the JSON contact objects
        ForEach ($adContact in $this.GetEntries("ADContacts")) {
            # Add an OZOADContact object to the adContacts list
            $this.adContacts.Add(([OZOADContact]::new($adContact,$this.ScriptCmdlet)))
        }
        # Iterate over the JSON group objects
        ForEach ($adGroup in $this.GetEntries("ADGroups")) {
            # Add an OZOADGroup object to the adGroups list
            $this.adGroups.Add(([OZOADGroup]::new($adGroup,$this.ScriptCmdlet)))
        }
        # Iterate over the JSON Group Policy objects
        ForEach ($adGPO in $this.GetEntries("ADGroupPolicyObjects")) {
            # Add an OZOADGPO object to the adGPOs list
            $this.adGPOs.Add(([OZOADGPO]::new($adGPO,$this.ScriptCmdlet)))
        }
        # Iterate over the JSON user objects
        ForEach ($adUser in $this.GetEntries("ADUsers")) {
            # Add an OZOADUser object to the adUsers list
            $this.adUsers.Add(([OZOADUser]::new($adUser,$this.adDomain.DNSRoot,$this.GetPasswordNeverExpires($adUser),$this.ScriptCmdlet)))
        }
    }
    # METHODS: NestGroups method; a second pass over the groups, so a parent group can come later in the configuration
    Hidden [Void] NestGroups() {
        # Get the names of the groups created in this run; a group that existed before the run is left alone
        $Created = [System.Collections.Generic.HashSet[String]]::new([System.StringComparer]::OrdinalIgnoreCase)
        # Iterate over the groups
        ForEach ($adGroup in $this.adGroups) {
            # Determine if this group was created, or would be
            If ($adGroup.Pending -eq $true) {
                # Group was created, or would be; add its name
                $Created.Add($adGroup.Name) | Out-Null
            }
        }
        # Iterate over the groups
        ForEach ($adGroup in $this.adGroups) {
            # Determine if this entry's group was created in this run, by this entry or by another entry with the same name
            If ($Created.Contains($adGroup.Name) -eq $true) {
                # Group was created in this run; add it to its parent groups
                $adGroup.AddToParentGroups()
            }
        }
    }
    # METHODS: ManageDefaultObjects method
    Hidden [Void] ManageDefaultObjects() {
        # Get the target OUs
        $DefaultOUs = [OZOADObject]::GetValue($this.Json,"ADDefaultObjectsOUs")
        $Targets = @{
            user  = [OZOADObject]::GetValue($DefaultOUs,"Users")
            group = [OZOADObject]::GetValue($DefaultOUs,"Groups")
        }
        # Determine if the configuration names no target OU
        If ([String]::IsNullOrWhiteSpace($Targets["user"]) -eq $true -And [String]::IsNullOrWhiteSpace($Targets["group"]) -eq $true) {
            # Configuration names no target OU, so there is nothing to move; return
            return
        }
        # Local variables
        $adObjects = @()
        # Try to get the objects in the Users container
        Try {
            $adObjects = @(Get-ADObject -Filter * -SearchBase $this.adDomain.UsersContainer -ErrorAction Stop)
            # Success
        } Catch {
            # Failure; log an error and set Success
            $this.ozoLogger.Write(("Failed to list the objects in " + $this.adDomain.UsersContainer + " with error " + $_.Exception.Message),"Error")
            $this.Success = $false
        }
        # Iterate over the objects
        ForEach ($adObject in $adObjects) {
            # Get the target OU for this class of object
            [String] $Target = $Targets[[String]$adObject.ObjectClass]
            # Determine if there is a target OU and ShouldProcess allows the move; ShouldProcess honours -WhatIf and -Confirm
            If ([String]::IsNullOrWhiteSpace($Target) -eq $false -And $this.ScriptCmdlet.ShouldProcess($adObject.DistinguishedName,("Move to " + $Target)) -eq $true) {
                # Move is allowed; try to move the object
                Try {
                    Move-ADObject -Identity $adObject.DistinguishedName -TargetPath $Target -Confirm:$false -ErrorAction Stop
                    # Success
                } Catch {
                    # Failure; log an error and set Success
                    $this.ozoLogger.Write(("Failed to move " + $adObject.DistinguishedName + " to " + $Target + " with error " + $_.Exception.Message),"Error")
                    $this.Success = $false
                }
            }
        }
    }
    # METHODS: Report method
    Hidden [Void] Report() {
        # Get all the objects
        $adObjects = @($this.GetObjects())
        # Determine if no object was processed
        If ($adObjects.Count -eq 0) {
            # No object was processed; log a warning, which is not a failure, and return
            $this.ozoLogger.Write("No objects were processed.","Warning")
            return
        }
        # Determine if any object failed
        If (@($adObjects | Where-Object { $_.Success -eq $false }).Count -gt 0) {
            # At least one object failed; set Success
            $this.Success = $false
        }
        # Define the worksheets
        $Worksheets = @(
            @{ Name = "Computers"; Column = "Computer Name"; Objects = $this.adComputers },
            @{ Name = "Contacts";  Column = "Contact Name";  Objects = $this.adContacts },
            @{ Name = "Groups";    Column = "Group Name";    Objects = $this.adGroups },
            @{ Name = "GPOs";      Column = "GPO Name";      Objects = $this.adGPOs },
            @{ Name = "OUs";       Column = "OU";            Objects = $this.adOUs },
            @{ Name = "Users";     Column = "User Name";     Objects = $this.adUsers }
        )
        # Iterate over the worksheets
        ForEach ($Worksheet in $Worksheets) {
            # Get the rows of this worksheet
            $Worksheet["Rows"] = @($Worksheet.Objects | Select-Object -Property @{Name=$Worksheet.Column;Expression={$_.Name}},Success,@{Name="Messages";Expression={$_.Messages -Join "; "}})
        }
        # Determine if ShouldProcess allows the report; ShouldProcess honours -WhatIf and -Confirm
        If ($this.ScriptCmdlet.ShouldProcess($this.excelPath,"Export Excel report") -eq $true) {
            # Report is allowed; try to write it
            Try {
                # Iterate over the worksheets
                ForEach ($Worksheet in $Worksheets) {
                    # Export this worksheet; one with no rows is still written
                    $Worksheet.Rows | Export-Excel -WorksheetName $Worksheet.Name -Path $this.excelPath -ErrorAction Stop
                }
                # Determine if the report does not exist
                If ((Test-Path -LiteralPath $this.excelPath -PathType Leaf) -eq $false) {
                    # Report does not exist
                    throw "The file does not exist."
                }
                # Success; log the report path
                $this.ozoLogger.Write(("For additional information, please see " + $this.excelPath + "."),"Information")
            } Catch {
                # Failure; log an error and set Success
                $this.ozoLogger.Write(("Failed to write " + $this.excelPath + " with error " + $_.Exception.Message),"Error")
                $this.Success = $false
            }
        }
        # Determine if the session is interactive
        If ([Environment]::UserInteractive -eq $true) {
            # Session is interactive; iterate over the worksheets
            ForEach ($Worksheet in $Worksheets) {
                # Show this worksheet to the operator
                $Worksheet.Rows | Format-Table | Out-Host
            }
        }
    }
    # METHODS: GetObjects method; returns every object, in the order in which they were managed
    [OZOADObject[]] GetObjects() {
        # Return
        return [OZOADObject[]]@($this.adOUs + $this.adComputers + $this.adContacts + $this.adGroups + $this.adGPOs + $this.adUsers)
    }
    # METHODS: GetResults method; returns a result for each object, with only the properties that callers need
    [PSCustomObject[]] GetResults() {
        # Return
        return [PSCustomObject[]]@($this.GetObjects() | ForEach-Object {
            [PSCustomObject]@{
                PSTypeName = "OZOADObjectResult"
                ObjectType = $_.ObjectType
                Name       = $_.Name
                Success    = $_.Success
                Messages   = [String[]]@($_.Messages)
            }
        })
    }
}

# MAIN
# Determine if the operator did not specify a configuration file
If ($PSBoundParameters.ContainsKey("Configuration") -eq $false) {
    # Operator did not specify a configuration file; use the default
    $Configuration = (Join-Path -Path $PSScriptRoot -ChildPath "ozo-ad-manage-directory-objects.json")
}
# Create an OZOMain object; the constructor runs the whole process
[OZOMain] $ozoMain = [OZOMain]::new($Configuration,$OutDir,$PSCmdlet)
# Determine if the operator asked for the results
If ($PassThru -eq $true) {
    # Operator asked for the results; write them to the pipeline
    $ozoMain.GetResults()
}
# Determine if the process failed
If ($ozoMain.Success -eq $false) {
    # Process failed; get the first script named on the command line, which is the script that this PowerShell process was started to run, if any
    [String] $startedScript = ([Environment]::GetCommandLineArgs() | Where-Object { $_ -Like "*.ps1" } | Select-Object -First 1)
    # Determine if it is this script and the process was not started with -NoExit
    If ($startedScript -Match ('(^|[\\/])' + [Regex]::Escape((Split-Path -Path $PSCommandPath -Leaf)) + '$') -And @([Environment]::GetCommandLineArgs() | Where-Object { $_ -Match '^[-/]+noe' }).Count -eq 0) {
        # Process was started to run this script; set its exit code, because loading ImportExcel through #Requires makes PowerShell ignore the code given to exit
        $Host.SetShouldExit(1)
    }
    # Exit with a non-zero code so callers such as scheduled tasks can detect the failure
    exit 1
}
