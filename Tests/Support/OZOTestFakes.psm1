# Fake ActiveDirectory, GroupPolicy, ImportExcel, OZO and OZOLogger commands for the unit tests. OZOTestSupport.ps1
# writes one fake module for each, all with a copy of this file as the root module; each exports only its own commands.
# The commands work on $global:OZOTestState, an in-memory directory. In a child process, they load it from the JSON
# file named by the environment variable OZO_TEST_STATE. Calling a function while the module loads, as the real
# ImportExcel does, also makes PowerShell ignore the script's exit code; the child process tests rely on that.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Five fake modules share one fake directory with the tests; it is removed in AfterAll.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSShouldProcess', '', Justification = 'The fakes accept -WhatIf and -Confirm as the real commands do, and change nothing real.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification = 'The fakes declare the real parameters so that a misspelt one fails to bind.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '', Justification = 'Replacing the real commands is the purpose of this file.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test fakes; they change nothing real.')]
Param ()

# Define the exception that the real Get-AD* commands throw for a missing object, so that the full type name matches
If ($null -eq ('Microsoft.ActiveDirectory.Management.ADIdentityNotFoundException' -as [Type])) {
    Add-Type -TypeDefinition 'namespace Microsoft.ActiveDirectory.Management { public class ADIdentityNotFoundException : System.Exception { public ADIdentityNotFoundException(string message) : base(message) { } public bool IsFake { get { return true; } } } }'
}

# New-OZOTestState function; private
Function New-OZOTestState {
    $global:OZOTestState = [PSCustomObject]@{
        Existing  = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::OrdinalIgnoreCase)
        Failures  = @{}
        Calls     = [System.Collections.Generic.List[PSCustomObject]]::new()
        Log       = [System.Collections.Generic.List[PSCustomObject]]::new()
        Sheets    = @{}
        Container = @()
        SafeRoot  = $null
        CallFile  = $null
    }
}

# Determine if this is a child process that has not loaded its state yet
If ($null -eq (Get-Variable -Name OZOTestState -Scope Global -ErrorAction SilentlyContinue)) {
    New-OZOTestState
    If ([String]::IsNullOrEmpty($env:OZO_TEST_STATE) -eq $false) {
        $Saved = Get-Content -LiteralPath $env:OZO_TEST_STATE -Raw | ConvertFrom-Json
        ForEach ($Item in @($Saved.Existing)) { $null = $global:OZOTestState.Existing.Add($Item) }
        ForEach ($Property in @($Saved.Failures.PSObject.Properties | Where-Object { $null -ne $_ })) { $global:OZOTestState.Failures[$Property.Name] = $Property.Value }
        $global:OZOTestState.SafeRoot = $Saved.SafeRoot
        $global:OZOTestState.CallFile = $Saved.CallFile
    }
}

# Add-OZOTestCall function; private; records a call, then throws if the test asked for this command, or this command and target, to fail
Function Add-OZOTestCall ([String]$Command, [System.Collections.IDictionary]$Bound, [String]$Target) {
    $Copy = @{}
    ForEach ($Key in $Bound.Keys) { $Copy[$Key] = $Bound[$Key] }
    $global:OZOTestState.Calls.Add([PSCustomObject]@{ Command = $Command; Target = $Target; Parameters = $Copy })
    If ($null -ne $global:OZOTestState.CallFile) { Add-Content -LiteralPath $global:OZOTestState.CallFile -Value ($Command + "|" + $Target) -WhatIf:$false }
    ForEach ($Key in @($Command, ($Command + "|" + $Target))) {
        If ($global:OZOTestState.Failures.ContainsKey($Key)) { throw [System.InvalidOperationException]::new($global:OZOTestState.Failures[$Key]) }
    }
}
# Find-OZOTestObject function; private; returns the object or throws as the real commands do
Function Find-OZOTestObject ([String]$Class, [String]$Identity) {
    If ($global:OZOTestState.Existing.Contains($Class + ":" + $Identity) -eq $false) {
        throw [Microsoft.ActiveDirectory.Management.ADIdentityNotFoundException]::new("Cannot find an object with identity: '" + $Identity + "'.")
    }
    [PSCustomObject]@{ Name = $Identity }
}
# New-OZOTestObject function; private
Function New-OZOTestObject ([String]$Class, [String]$Identity) {
    If ($global:OZOTestState.Existing.Add($Class + ":" + $Identity) -eq $false) { throw "The specified object already exists" }
}

# ActiveDirectory
Function Get-ADDomain {
    [CmdletBinding()] Param ()
    Add-OZOTestCall "Get-ADDomain" $PSBoundParameters ""
    # Name is the short name in a real domain too, which is why the script must use DNSRoot
    [PSCustomObject]@{ Name = "contoso"; DNSRoot = "contoso.com"; UsersContainer = "CN=Users,DC=contoso,DC=com" }
}
Function Get-ADOrganizationalUnit {
    [CmdletBinding()] Param ([Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()]$Identity)
    Add-OZOTestCall "Get-ADOrganizationalUnit" $PSBoundParameters $Identity
    Find-OZOTestObject "ou" $Identity
}
Function Get-ADComputer {
    [CmdletBinding()] Param ([Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()]$Identity)
    Add-OZOTestCall "Get-ADComputer" $PSBoundParameters $Identity
    Find-OZOTestObject "computer" $Identity
}
Function Get-ADGroup {
    [CmdletBinding()] Param ([Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()]$Identity)
    Add-OZOTestCall "Get-ADGroup" $PSBoundParameters $Identity
    Find-OZOTestObject "group" $Identity
}
Function Get-ADUser {
    [CmdletBinding()] Param ([Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()]$Identity)
    Add-OZOTestCall "Get-ADUser" $PSBoundParameters $Identity
    Find-OZOTestObject "user" $Identity
}
Function Get-ADObject {
    [CmdletBinding(DefaultParameterSetName = "Filter")] Param (
        [Parameter(Mandatory = $true, ParameterSetName = "Filter")]$Filter,
        [Parameter(Mandatory = $true, ParameterSetName = "LDAPFilter")][String]$LDAPFilter,
        [String]$SearchBase
    )
    Add-OZOTestCall "Get-ADObject" $PSBoundParameters $SearchBase
    If ([String]$Filter -eq "*") {
        $global:OZOTestState.Container
    } ElseIf ($LDAPFilter -match '^\(&\(objectClass=contact\)\(name=(.+)\)\)$' -and $global:OZOTestState.Existing.Contains("contact:" + $Matches[1])) {
        [PSCustomObject]@{ Name = $Matches[1]; ObjectClass = "contact" }
    }
}
Function New-ADOrganizationalUnit {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([Parameter(Mandatory = $true)][String]$Name, [String]$Path)
    Add-OZOTestCall "New-ADOrganizationalUnit" $PSBoundParameters $Name
    New-OZOTestObject "ou" ("OU=" + $Name + "," + $Path)
}
Function New-ADComputer {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([Parameter(Mandatory = $true)][String]$Name, [String]$DisplayName, [Boolean]$Enabled, [String]$Path)
    Add-OZOTestCall "New-ADComputer" $PSBoundParameters $Name
    New-OZOTestObject "computer" $Name
}
Function New-ADObject {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([Parameter(Mandatory = $true)][String]$Name, [Parameter(Mandatory = $true)][String]$Type, [String]$Path, [Hashtable]$OtherAttributes)
    Add-OZOTestCall "New-ADObject" $PSBoundParameters $Name
    New-OZOTestObject $Type $Name
}
Function New-ADGroup {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([Parameter(Mandatory = $true)][String]$Name, [Parameter(Mandatory = $true)]$GroupScope, [String]$Path)
    Add-OZOTestCall "New-ADGroup" $PSBoundParameters $Name
    New-OZOTestObject "group" $Name
}
Function New-ADUser {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([Parameter(Mandatory = $true)][String]$Name, [String]$SamAccountName, [String]$UserPrincipalName, [SecureString]$AccountPassword, [Boolean]$Enabled, [String]$Path, [String]$GivenName, [String]$Surname, [String]$DisplayName, [String]$Title, [String]$Division, [String]$EmployeeID, [Boolean]$PasswordNeverExpires)
    Add-OZOTestCall "New-ADUser" $PSBoundParameters $SamAccountName
    New-OZOTestObject "user" $SamAccountName
}
Function Add-ADGroupMember {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([Parameter(Mandatory = $true)][String]$Identity, [Parameter(Mandatory = $true)]$Members)
    Add-OZOTestCall "Add-ADGroupMember" $PSBoundParameters ($Identity + "<" + $Members)
    $null = Find-OZOTestObject "group" $Identity
}
Function Move-ADObject {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Identity, [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$TargetPath)
    Add-OZOTestCall "Move-ADObject" $PSBoundParameters $Identity
}

# GroupPolicy
Function Get-GPO {
    [CmdletBinding()] Param ([String]$Name, [Switch]$All)
    Add-OZOTestCall "Get-GPO" $PSBoundParameters $Name
    ForEach ($Item in @($global:OZOTestState.Existing | Where-Object { $_ -like "gpo:*" })) {
        If ($All -or $Item -eq ("gpo:" + $Name)) { [PSCustomObject]@{ DisplayName = $Item.Substring(4) } }
    }
}
Function New-GPO {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([Parameter(Mandatory = $true)][String]$Name)
    Add-OZOTestCall "New-GPO" $PSBoundParameters $Name
    New-OZOTestObject "gpo" $Name
    [PSCustomObject]@{ DisplayName = $Name }
}
Function New-GPLink {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([Parameter(Mandatory = $true)][String]$Name, [Parameter(Mandatory = $true)][String]$Target)
    Add-OZOTestCall "New-GPLink" $PSBoundParameters ($Name + ">" + $Target)
    [PSCustomObject]@{ DisplayName = $Name }
}

# ImportExcel
Function Export-Excel {
    [CmdletBinding()] Param ([Parameter(ValueFromPipeline = $true)]$InputObject, [String]$WorksheetName, [String]$Path)
    Begin {
        # Refuse a path outside the tests' own folder, so no test can write a report anywhere else
        If ([System.IO.Path]::GetFullPath($Path).StartsWith($global:OZOTestState.SafeRoot + "\", [StringComparison]::OrdinalIgnoreCase) -eq $false) { throw ("Fake Export-Excel refused a path outside the test folder: " + $Path) }
        Add-OZOTestCall "Export-Excel" $PSBoundParameters $WorksheetName
        $Rows = [System.Collections.Generic.List[Object]]::new()
    }
    Process { If ($null -ne $InputObject) { $Rows.Add($InputObject) } }
    End {
        $global:OZOTestState.Sheets[$WorksheetName] = $Rows.ToArray()
        ConvertTo-Json -InputObject $global:OZOTestState.Sheets -Depth 5 | Set-Content -LiteralPath $Path
    }
}

# OZO
Function Get-OZO8601Date {
    [CmdletBinding()] Param ([Switch]$Time)
    "20261209120000"
}

# OZOLogger; Write takes exactly two arguments, as the real class's method does
Class OZOTestLogger {
    [Void] Write([String]$Message, [String]$Level) { $global:OZOTestState.Log.Add([PSCustomObject]@{ Level = $Level; Message = $Message }) }
}
Function New-OZOLogger {
    [CmdletBinding()] Param ()
    [OZOTestLogger]::new()
}
