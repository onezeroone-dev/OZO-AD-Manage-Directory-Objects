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
    The ozo-ad-manage-directory-objects script reads a JSON configuration file and creates the organizational units, computers, contacts, groups, empty Group Policy objects (GPOs) and users that it defines, in that order. It then adds each group that it created to its parent groups, and moves the users and groups in the domain's Users container to the organizational units named in ADDefaultObjectsOUs, if any. It is designed for a new, empty directory: an object that already exists is skipped and isn't updated.

    Warning: ADDefaultObjectsOUs moves every user and group in the Users container, including Administrator, krbtgt and Domain Admins. GPOs linked to the target organizational unit then apply to Administrator. AdminSDHolder protects Domain Admins and similar groups from delegated permissions, but not others, such as Group Policy Creator Owners and DnsAdmins, so don't delegate group permissions on that organizational unit.

    By default, the passwords of the users that the script creates expire as the domain's policy says. Set PasswordNeverExpires to true or false in the configuration's ADUserDefaults object to choose for every new user, or in an ADUsers entry to choose for that user; the user's own value wins. Passwords that never expire suit labs and service accounts, not people's accounts in production. New users aren't asked to change their password when they first sign in.

    If Active Directory rejects a new user's password, the script removes the account that it just made, and the next run can try again. If the account can't be removed, the message says that a disabled account was left.

    Each entry in the configuration becomes one row in an Excel (.xlsx) report that has one worksheet for each kind of object and shows each object's name, whether it succeeded, and any messages. One entry that fails doesn't stop the others. The script exits with code 1 if the configuration or the environment is invalid, any entry fails, a default object can't be moved, or the report can't be written. An object that already exists isn't a failure. If the report can't be written, the result of every entry is logged instead.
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
    Requires Windows PowerShell 5.1; PowerShell 7 refuses to run this script, because it can't find the GroupPolicy module. Also requires the ActiveDirectory and GroupPolicy modules, which are part of the Remote Server Administration Tools, and the ImportExcel (7.8.10 or later), OZO (1.9.1 or later) and OZOLogger (1.2.1 or later) modules. Run it as a user with rights to create these objects in the domain, and to delete users. All the Active Directory and Group Policy work in a run goes to one domain controller.

    The configuration file holds passwords as plain text, and whoever can change it can use your domain rights. Keep it in a folder that only administrators can open (other users can read the script's own folder when the script is installed for all users), delete it after the run, and never commit it to source control. The script never writes a password to its log, messages or report, and reads the file in a way that PowerShell's module logging doesn't record. After an Invalid JSON error, close the PowerShell window before you share anything from it, because Windows PowerShell keeps the file's text in $Error. The Excel report holds no passwords, but it maps your directory, so treat it as sensitive.

    Save the configuration file as UTF-8, with or without a byte order mark. The script also reads ANSI.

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
    # PROPERTIES: Hidden Strings
    Hidden [String] $Server = $null
    # PROPERTIES: String Lists
    [System.Collections.Generic.List[String]] $Messages = @()
    # PROPERTIES: Hidden PSCmdlets
    Hidden [System.Management.Automation.PSCmdlet] $ScriptCmdlet = $null
    # PROPERTIES: Hidden Hashtables
    Hidden [Hashtable] $Parameters = @{}
    # METHODS: Constructor method
    OZOADObject([String]$ObjectType,[String]$Server,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) {
        # Set properties; Server is the domain controller that the whole run uses, and ScriptCmdlet is the script's own $PSCmdlet, so methods can honour -WhatIf and -Confirm
        $this.ObjectType   = $ObjectType
        $this.Server       = $Server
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
    # METHODS: Approve method; returns Approved, WhatIf, Declined or Failed
    Hidden [String] Approve([String]$Target,[String]$Action) {
        # Local variables
        [System.Management.Automation.ShouldProcessReason] $Reason = [System.Management.Automation.ShouldProcessReason]::None
        [String] $Description = ('Performing the operation "' + $Action + '" on target "' + $Target + '".')
        # Try to ask ShouldProcess, which honours -WhatIf and -Confirm, and throws if it can't prompt the operator
        Try {
            # Determine if ShouldProcess allows the change
            If ($this.ScriptCmdlet.ShouldProcess($Description,$Description,"Confirm",[ref]$Reason) -eq $true) {
                # Change is allowed; return
                return "Approved"
            }
            # Success; change is not allowed
        } Catch {
            # Failure; fail and return
            $this.Fail("Asking for approval failed with error " + $_.Exception.Message)
            return "Failed"
        }
        # Determine if the change was refused because of -WhatIf
        If ($Reason -eq [System.Management.Automation.ShouldProcessReason]::WhatIf) {
            # Script is running with -WhatIf; return
            return "WhatIf"
        }
        # Operator declined the change; return
        return "Declined"
    }
    # METHODS: Exists method; each class overrides it
    Hidden [Boolean] Exists() {
        # Class does not override this method; throw
        throw "Not implemented."
    }
    # METHODS: Create method; each class overrides it
    Hidden [Void] Create() {
        # Class does not override this method; throw
        throw "Not implemented."
    }
    # METHODS: Manage method; creates the object if it doesn't exist
    Hidden [Void] Manage([String]$Target) {
        # Try to find the object
        Try {
            # Determine if the object already exists
            If ($this.Exists() -eq $true) {
                # Object already exists; skip it and return
                $this.Messages.Add($this.ObjectType + " already exists; skipping")
                return
            }
            # Success; object does not exist
        } Catch {
            # Failure; determine if the error is anything other than not found, because only that means the object can be created
            If ([OZOADObject]::IsNotFound($_) -eq $false) {
                # Lookup failed; fail and return
                $this.Fail($this.ObjectType + " lookup failed with error " + $_.Exception.Message)
                return
            }
        }
        # Switch on whether the change is approved
        Switch ($this.Approve($Target,("Create " + $this.ObjectType))) {
            "Approved" {
                # Change is approved; try to create the object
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
                # Script is running with -WhatIf; add a message
                $this.Messages.Add($this.ObjectType + " would be created")
                $this.Pending = $true
            }
            "Declined" {
                # Operator declined the change; add a message
                $this.Messages.Add($this.ObjectType + " creation declined")
            }
        }
    }
    # METHODS: AddToGroup method
    Hidden [Void] AddToGroup([String]$Group,[String]$Member,[String]$FailureMessage) {
        # Switch on whether the change is approved
        Switch ($this.Approve(("group " + $Group),("Add member " + $Member))) {
            "Approved" {
                # Change is approved; try to add the member to the group
                Try {
                    Add-ADGroupMember -Identity $Group -Members $Member -Server $this.Server -Confirm:$false -ErrorAction Stop
                    # Success
                } Catch {
                    # Failure
                    $this.Fail($FailureMessage + $_.Exception.Message)
                }
            }
            "WhatIf" {
                # Script is running with -WhatIf; add a message
                $this.Messages.Add("Would be added to the " + $Group + " group")
            }
            "Declined" {
                # Operator declined the change; add a message
                $this.Messages.Add("Adding to the " + $Group + " group declined")
            }
        }
    }
}

# OZOADOU class
Class OZOADOU : OZOADObject {
    # METHODS: Constructor method
    OZOADOU([Object]$adOU,[String]$Server,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("Organizational Unit",$Server,$ScriptCmdlet) {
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
        return ($null -ne (Get-ADOrganizationalUnit -Identity $this.Name -Server $this.Server -ErrorAction Stop))
    }
    # METHODS: Create method
    Hidden [Void] Create() {
        # Local variables; only a variable can be splatted
        $Splat = $this.Parameters
        # Create the OU
        New-ADOrganizationalUnit @Splat -Server $this.Server -Confirm:$false -ErrorAction Stop
    }
}

# OZOADComputer class
Class OZOADComputer : OZOADObject {
    # METHODS: Constructor method
    OZOADComputer([Object]$adComputer,[String]$Server,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("Computer",$Server,$ScriptCmdlet) {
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
        return ($null -ne (Get-ADComputer -Identity $this.Name -Server $this.Server -ErrorAction Stop))
    }
    # METHODS: Create method
    Hidden [Void] Create() {
        # Local variables; only a variable can be splatted
        $Splat = $this.Parameters
        # Create the computer
        New-ADComputer @Splat -Server $this.Server -Confirm:$false -ErrorAction Stop
    }
}

# OZOADContact class
Class OZOADContact : OZOADObject {
    # METHODS: Constructor method
    OZOADContact([Object]$adContact,[String]$Server,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("Contact",$Server,$ScriptCmdlet) {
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
            # Define parameters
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
        return (@(Get-ADObject -LDAPFilter ("(&(objectClass=contact)(name=" + $Escaped + "))") -Server $this.Server -ErrorAction Stop).Count -gt 0)
    }
    # METHODS: Create method
    Hidden [Void] Create() {
        # Local variables; only a variable can be splatted
        $Splat = $this.Parameters
        # Create the contact
        New-ADObject @Splat -Server $this.Server -Confirm:$false -ErrorAction Stop
    }
}

# OZOADGroup class
Class OZOADGroup : OZOADObject {
    # PROPERTIES: String Arrays
    [String[]] $ParentGroups = @()
    # METHODS: Constructor method
    OZOADGroup([Object]$adGroup,[String]$Server,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("Group",$Server,$ScriptCmdlet) {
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
        return ($null -ne (Get-ADGroup -Identity $this.Name -Server $this.Server -ErrorAction Stop))
    }
    # METHODS: Create method
    Hidden [Void] Create() {
        # Local variables; only a variable can be splatted
        $Splat = $this.Parameters
        # Create the group
        New-ADGroup @Splat -Server $this.Server -Confirm:$false -ErrorAction Stop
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
    OZOADGPO([Object]$adGPO,[String]$Server,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("Group Policy Object",$Server,$ScriptCmdlet) {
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
        return (@(Get-GPO -All -Server $this.Server -ErrorAction Stop | Where-Object { $_.DisplayName -eq $this.Name }).Count -gt 0)
    }
    # METHODS: Create method
    Hidden [Void] Create() {
        # Create the GPO
        New-GPO -Name $this.Name -Server $this.Server -Confirm:$false -ErrorAction Stop | Out-Null
    }
    # METHODS: LinkTo method
    Hidden [Void] LinkTo([String]$OU) {
        # Switch on whether the change is approved
        Switch ($this.Approve($OU,("Link Group Policy Object " + $this.Name))) {
            "Approved" {
                # Change is approved; try to link the GPO to the OU
                Try {
                    New-GPLink -Name $this.Name -Target $OU -Server $this.Server -Confirm:$false -ErrorAction Stop | Out-Null
                    # Success
                } Catch {
                    # Failure
                    $this.Fail("Linking GPO to " + $OU + " failed with error " + $_.Exception.Message)
                }
            }
            "WhatIf" {
                # Script is running with -WhatIf; add a message
                $this.Messages.Add("Would be linked to " + $OU)
            }
            "Declined" {
                # Operator declined the change; add a message
                $this.Messages.Add("Linking to " + $OU + " declined")
            }
        }
    }
}

# OZOADUser class
Class OZOADUser : OZOADObject {
    # PROPERTIES: Hidden SecureStrings
    Hidden [System.Security.SecureString] $Password = $null
    # METHODS: Constructor method; NeverExpires is true, false, or null to leave it to the domain
    OZOADUser([Object]$adUser,[String]$DNSRoot,[Object]$NeverExpires,[String]$Server,[System.Management.Automation.PSCmdlet]$ScriptCmdlet) : base("User",$Server,$ScriptCmdlet) {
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
                # Password is usable; protect it and define parameters; the Create method sets the password and enables the account
                $this.Password   = [OZOADUser]::ProtectPassword($adUser.Password)
                $this.Parameters = @{
                    Name                = $this.Name
                    DisplayName         = $this.Name
                    SamAccountName      = $adUser.SamAccountName
                    UserPrincipalName   = ([String]$adUser.SamAccountName + "@" + $DNSRoot)
                    PasswordNotRequired = $false
                    Enabled             = $false
                    Path                = $adUser.Path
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
        return ($null -ne (Get-ADUser -Identity $this.Parameters["SamAccountName"] -Server $this.Server -ErrorAction Stop))
    }
    # METHODS: Create method; sets the password after creating the account, because New-ADUser leaves a disabled account behind when AD rejects the password
    Hidden [Void] Create() {
        # Local variables; only a variable can be splatted
        $Splat = $this.Parameters
        # Create the account, disabled, and keep its GUID; the removal below uses it, so no other account can be removed
        $User = (New-ADUser @Splat -PassThru -Server $this.Server -Confirm:$false -ErrorAction Stop)
        # Determine if AD did not return the GUID
        If ($null -eq $User -Or $null -eq $User.ObjectGUID -Or $User.ObjectGUID -eq [Guid]::Empty) {
            # AD did not return the GUID; throw, because without it the account can't safely be finished or removed
            throw ("AD didn't return the new account's GUID; a disabled account " + $this.Parameters["SamAccountName"] + " may have been left and must be checked by hand")
        }
        # AD returned the GUID; set the local variables, with Failure describing the step that is next
        [Guid] $Guid = $User.ObjectGUID
        [String] $Failure = "The password was rejected with error "
        # Try to finish the account
        Try {
            # Set the password
            Set-ADAccountPassword -Identity $Guid -Reset -NewPassword $this.Password -Server $this.Server -Confirm:$false -ErrorAction Stop
            # Password is set; enable the account, making sure that it requires a password
            $Failure = "Enabling the account failed with error "
            Set-ADUser -Identity $Guid -Enabled $true -PasswordNotRequired $false -Server $this.Server -Confirm:$false -ErrorAction Stop
            # Success
        } Catch {
            # Failure; add the error to the message and try to remove the account, so the next run tries again instead of skipping it
            $Failure += $_.Exception.Message
            Try {
                Remove-ADUser -Identity $Guid -Server $this.Server -Confirm:$false -ErrorAction Stop
                # Success
            } Catch {
                # Failure; throw, so the operator knows that the account was left
                throw ($Failure + "; removing the incomplete account failed with error " + $_.Exception.Message + "; the disabled account " + $this.Parameters["SamAccountName"] + " was left and must be deleted by hand")
            }
            # Account was removed; throw, so the entry still fails
            throw ($Failure + "; the incomplete account was removed")
        }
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
    [String] $Server    = $null
    # PROPERTIES: String Lists; the errors to log once the report is written
    [System.Collections.Generic.List[String]] $LateErrors = @()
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
            # Iterate over the errors raised since the first change
            ForEach ($LateError in $this.LateErrors) {
                # Log this error
                $this.WriteLate($LateError,"Error")
            }
        } Else {
            # Configuration or environment is invalid; set Success
            $this.Success = $false
        }
        # Determine if the process succeeded
        If ($this.Success -eq $true) {
            # Process succeeded; log a process end message
            $this.WriteLate("Process complete.","Information")
        } Else {
            # Process failed; log a process end message
            $this.WriteLate("Process complete with errors.","Warning")
        }
    }
    # METHODS: WriteLate method; logs a message once changes have begun, when a logging error must not stop the report, the results or the exit code
    Hidden [Void] WriteLate([String]$Message,[String]$Level) {
        # Try to log the message
        Try {
            $this.ozoLogger.Write($Message,$Level)
            # Success
        } Catch {
            # Failure; the message is in the event log, but the operator's preferences turned its console copy into an exception, so show it another way
            $Message | Out-Host
        }
    }
    # METHODS: AddLateError method; saves an error to log after the report is written
    Hidden [Void] AddLateError([String]$Message) {
        # Add the error and set Success
        $this.LateErrors.Add($Message)
        $this.Success = $false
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
            $this.Json = $this.ParseJson($this.ReadConfiguration())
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
    # METHODS: ReadConfiguration method; returns the text of the configuration file
    Hidden [String] ReadConfiguration() {
        # Try to read the file as UTF-8, or as its byte order mark says; Get-Content in Windows PowerShell 5.1 takes UTF-8 without a byte order mark for ANSI
        Try {
            # Success; return
            return [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $this.jsonPath -ErrorAction Stop).ProviderPath,[System.Text.UTF8Encoding]::new($false,$true))
        } Catch {
            # Failure; file is not valid UTF-8 or can't be read this way, so return it as Get-Content reads it, which earlier versions did
            return (Get-Content -LiteralPath $this.jsonPath -Raw -ErrorAction Stop)
        }
    }
    # METHODS: ParseJson method; calls the .NET method behind ConvertFrom-Json, because module logging would record the text given to the command itself, passwords included
    Hidden [Object] ParseJson([String]$Text) {
        # Local variables; JsonObject is found through the ConvertFrom-Json command, because naming a class that isn't loaded yet is an error
        [Type] $JsonObject = (Get-Command -Name "Microsoft.PowerShell.Utility\ConvertFrom-Json" -CommandType Cmdlet -ErrorAction Stop).ImplementingType.Assembly.GetType("Microsoft.PowerShell.Commands.JsonObject")
        [System.Management.Automation.ErrorRecord] $ErrorRecord = $null
        # Parse the text; the method throws some errors and returns the others in ErrorRecord
        $Return = $JsonObject::ConvertFromJson($Text,[ref]$ErrorRecord)
        # Determine if the method returned an error
        If ($null -ne $ErrorRecord) {
            # Method returned an error; throw it
            throw $ErrorRecord
        }
        # Determine if the result is a list of one item
        If ($Return -Is [Array] -And $Return.Count -eq 1) {
            # Result is a list of one item; return the item, as ConvertFrom-Json does in PowerShell 7
            return $Return[0]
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
        # Try to find a domain controller, so that the whole run uses the same one and never waits for replication, and get the domain information
        Try {
            $this.Server = [String](Get-ADRootDSE -ErrorAction Stop).dnsHostName
            # Determine if the domain controller has no name
            If ([String]::IsNullOrEmpty($this.Server) -eq $true) {
                # Domain controller has no name
                throw "The domain controller's name is missing."
            }
            $this.adDomain = (Get-ADDomain -Server $this.Server -ErrorAction Stop)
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
            $this.adOUs.Add(([OZOADOU]::new($adOU,$this.Server,$this.ScriptCmdlet)))
        }
        # Iterate over the JSON computer objects
        ForEach ($adComputer in $this.GetEntries("ADComputers")) {
            # Add an OZOADComputer object to the adComputers list
            $this.adComputers.Add(([OZOADComputer]::new($adComputer,$this.Server,$this.ScriptCmdlet)))
        }
        # Iterate over the JSON contact objects
        ForEach ($adContact in $this.GetEntries("ADContacts")) {
            # Add an OZOADContact object to the adContacts list
            $this.adContacts.Add(([OZOADContact]::new($adContact,$this.Server,$this.ScriptCmdlet)))
        }
        # Iterate over the JSON group objects
        ForEach ($adGroup in $this.GetEntries("ADGroups")) {
            # Add an OZOADGroup object to the adGroups list
            $this.adGroups.Add(([OZOADGroup]::new($adGroup,$this.Server,$this.ScriptCmdlet)))
        }
        # Iterate over the JSON Group Policy objects
        ForEach ($adGPO in $this.GetEntries("ADGroupPolicyObjects")) {
            # Add an OZOADGPO object to the adGPOs list
            $this.adGPOs.Add(([OZOADGPO]::new($adGPO,$this.Server,$this.ScriptCmdlet)))
        }
        # Iterate over the JSON user objects
        ForEach ($adUser in $this.GetEntries("ADUsers")) {
            # Add an OZOADUser object to the adUsers list
            $this.adUsers.Add(([OZOADUser]::new($adUser,$this.adDomain.DNSRoot,$this.GetPasswordNeverExpires($adUser),$this.Server,$this.ScriptCmdlet)))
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
            $adObjects = @(Get-ADObject -Filter * -SearchBase $this.adDomain.UsersContainer -Server $this.Server -ErrorAction Stop)
            # Success
        } Catch {
            # Failure; add an error
            $this.AddLateError("Failed to list the objects in " + $this.adDomain.UsersContainer + " with error " + $_.Exception.Message)
        }
        # Iterate over the objects
        ForEach ($adObject in $adObjects) {
            # Get the target OU for this class of object
            [String] $Target = $Targets[[String]$adObject.ObjectClass]
            # Determine if there is a target OU
            If ([String]::IsNullOrWhiteSpace($Target) -eq $false) {
                # There is a target OU; try to move the object
                Try {
                    # Determine if ShouldProcess allows the move; ShouldProcess honours -WhatIf and -Confirm, and throws if it can't prompt the operator
                    If ($this.ScriptCmdlet.ShouldProcess($adObject.DistinguishedName,("Move to " + $Target)) -eq $true) {
                        # Move is allowed; move the object
                        Move-ADObject -Identity $adObject.DistinguishedName -TargetPath $Target -Server $this.Server -Confirm:$false -ErrorAction Stop
                    }
                    # Success
                } Catch {
                    # Failure; add an error
                    $this.AddLateError("Failed to move " + $adObject.DistinguishedName + " to " + $Target + " with error " + $_.Exception.Message)
                }
            }
        }
    }
    # METHODS: GetResultText method; returns an object's result as one line of text, for the log
    Static [String] GetResultText([OZOADObject]$adObject) {
        # Control variable; most objects succeed
        [String] $Return = ("Result: " + $adObject.ObjectType + " " + $adObject.Name + " succeeded")
        # Determine if the object failed
        If ($adObject.Success -eq $false) {
            # Object failed; set return
            $Return = ("Result: " + $adObject.ObjectType + " " + $adObject.Name + " failed")
        }
        # Determine if the object has any messages
        If ($adObject.Messages.Count -gt 0) {
            # Object has messages; add them to return
            $Return += (": " + ($adObject.Messages -Join "; "))
        }
        # Return
        return $Return
    }
    # METHODS: GetCellText method; returns text that is safe to write to a cell, because ImportExcel writes text that starts with an equals sign as a formula
    Static [String] GetCellText([String]$Text) {
        # Determine if the text starts with an equals sign
        If ($Text.StartsWith("=",[System.StringComparison]::Ordinal) -eq $true) {
            # Text starts with an equals sign; return it with an apostrophe before it
            return ("'" + $Text)
        }
        # Return
        return $Text
    }
    # METHODS: Report method
    Hidden [Void] Report() {
        # Get all the objects
        $adObjects = @($this.GetObjects())
        # Determine if no object was processed
        If ($adObjects.Count -eq 0) {
            # No object was processed; log a warning, which is not a failure, and return
            $this.WriteLate("No objects were processed.","Warning")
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
            $Worksheet["Rows"] = @($Worksheet.Objects | Select-Object -Property @{Name=$Worksheet.Column;Expression={[OZOMain]::GetCellText($_.Name)}},Success,@{Name="Messages";Expression={[OZOMain]::GetCellText($_.Messages -Join "; ")}})
        }
        # Try to write the report
        Try {
            # Determine if ShouldProcess allows the report; ShouldProcess honours -WhatIf and -Confirm, and throws if it can't prompt the operator
            If ($this.ScriptCmdlet.ShouldProcess($this.excelPath,"Export Excel report") -eq $true) {
                # Report is allowed; iterate over the worksheets
                ForEach ($Worksheet in $Worksheets) {
                    # Export this worksheet; one with no rows is still written
                    $Worksheet.Rows | Export-Excel -WorksheetName $Worksheet.Name -Path $this.excelPath -NoHyperLinkConversion "*" -ErrorAction Stop
                }
                # Determine if the report does not exist
                If ((Test-Path -LiteralPath $this.excelPath -PathType Leaf) -eq $false) {
                    # Report does not exist; throw, so it is handled as a failure
                    throw "The file does not exist."
                }
                # Report exists; log the report path
                $this.ozoLogger.Write(("For additional information, please see " + $this.excelPath + "."),"Information")
            }
            # Success
        } Catch {
            # Failure; add an error
            $this.AddLateError("Failed to write " + $this.excelPath + " with error " + $_.Exception.Message)
            # Iterate over the objects
            ForEach ($adObject in $adObjects) {
                # Log this object's result, because the log is now the only record of it
                $this.WriteLate([OZOMain]::GetResultText($adObject),"Information")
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
# Variables; Problem is an unexpected error, if any
[OZOMain] $ozoMain = $null
$Problem = $null
# Try to create an OZOMain object; the constructor runs the whole process
Try {
    $ozoMain = [OZOMain]::new($Configuration,$OutDir,$PSCmdlet)
    # Success
} Catch {
    # Failure; keep the error, because a .NET exception would otherwise let the script run on and exit with 0
    $Problem = $_
}
# Determine if the process finished and the operator asked for the results
If ($null -ne $ozoMain -And $PassThru -eq $true) {
    # Process finished and operator asked for the results; write them to the pipeline
    $ozoMain.GetResults()
}
# Determine if the process failed
If ($null -eq $ozoMain -Or $ozoMain.Success -eq $false) {
    # Process failed; get the first script named on the command line, which is the script that this PowerShell process was started to run, if any
    [String] $startedScript = ([Environment]::GetCommandLineArgs() | Where-Object { $_ -Like "*.ps1" } | Select-Object -First 1)
    # Determine if it is this script and the process was not started with -NoExit
    If ($startedScript -Match ('(^|[\\/])' + [Regex]::Escape((Split-Path -Path $PSCommandPath -Leaf)) + '$') -And @([Environment]::GetCommandLineArgs() | Where-Object { $_ -Match '^[-/]+noe' }).Count -eq 0) {
        # Process was started to run this script; set its exit code, because loading ImportExcel through #Requires makes PowerShell ignore the code given to exit
        $Host.SetShouldExit(1)
    }
    # Determine if an unexpected error stopped the process
    If ($null -ne $Problem) {
        # Unexpected error stopped the process; report it as this script's own error, which a calling script can catch, after setting the exit code for one that doesn't
        $global:LASTEXITCODE = 1
        $PSCmdlet.ThrowTerminatingError($Problem)
    }
    # Exit with a non-zero code so callers such as scheduled tasks can detect the failure
    exit 1
}
