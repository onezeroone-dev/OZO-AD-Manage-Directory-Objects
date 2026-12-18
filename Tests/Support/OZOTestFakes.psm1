# Fake ActiveDirectory, GroupPolicy, ImportExcel, OZO and OZOLogger commands for the unit tests. OZOTestSupport.ps1
# writes one fake module for each, all with a copy of this file as the root module; each exports only its own commands.
# The commands work on $global:OZOTestState, an in-memory directory. In a child process, they load it from the JSON
# file named by the environment variable OZO_TEST_STATE. Calling a function while the module loads, as the real
# ImportExcel does, also makes PowerShell ignore the script's exit code; the child process tests rely on that.
# The fake Export-Excel records each cell as the real one (ImportExcel 7.8.10) writes it: a string starting with = becomes
# an object with Formula, a well-formed absolute URI an object with Hyperlink (unless NoHyperLinkConversion is *), a
# number-like string a number, and any other object that isn't a value type, such as the StringBuilder that
# ConvertTo-OZOExcelLiteral returns, the text of its ToString(); the texts of those objects are also recorded in Literals.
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
        Users     = @{}
        Guids     = $null
        Server    = "dc1.contoso.com"
        ConsoleErrors = $false
        LoggerBroken = $false
        NoReport  = $false
        Rejected  = [System.Collections.Generic.HashSet[String]]::new([StringComparer]::OrdinalIgnoreCase)
        Failures  = @{}
        Calls     = [System.Collections.Generic.List[PSCustomObject]]::new()
        Log       = [System.Collections.Generic.List[PSCustomObject]]::new()
        Sheets    = @{}
        Literals  = @{}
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
        $global:OZOTestState.Container = @($Saved.Container)
        $global:OZOTestState.LoggerBroken = $Saved.LoggerBroken
    }
}

# Add-OZOTestCall function; private; records a call, then throws if the test asked for this command, or this command and target, to fail
Function Add-OZOTestCall ([String]$Command, [System.Collections.IDictionary]$Bound, [String]$Target) {
    $Copy = @{}
    ForEach ($Key in $Bound.Keys) { $Copy[$Key] = $Bound[$Key] }
    $global:OZOTestState.Calls.Add([PSCustomObject]@{ Command = $Command; Target = $Target; Parameters = $Copy })
    If ($null -ne $global:OZOTestState.CallFile) { Add-Content -LiteralPath $global:OZOTestState.CallFile -Value ($Command + "|" + $Target) -WhatIf:$false -Confirm:$false }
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
# Find-OZOTestUser function; private; returns the user with this GUID or throws as the real commands do
Function Find-OZOTestUser ([Guid]$Identity) {
    If ($global:OZOTestState.Users.ContainsKey([String]$Identity) -eq $false) {
        throw [Microsoft.ActiveDirectory.Management.ADIdentityNotFoundException]::new("Cannot find an object with identity: '" + $Identity + "'.")
    }
    $global:OZOTestState.Users[[String]$Identity]
}
# Set-OZOTestPassword function; private; rejects the password of a user that the test lists in Rejected, unless the account requires none
Function Set-OZOTestPassword ($User) {
    If ($global:OZOTestState.Rejected.Contains($User.SamAccountName) -and $User.PasswordNotRequired -eq $false) { throw "The password does not meet the requirements" }
    $User.HasPassword = $true
}
# Enable-OZOTestUser function; private; an account that requires a password can't be enabled without one
Function Enable-OZOTestUser ($User) {
    If ($User.HasPassword -eq $false -and $User.PasswordNotRequired -eq $false) { throw "The password does not meet the requirements" }
    $User.Enabled = $true
}

# ActiveDirectory
Function Get-ADRootDSE {
    [CmdletBinding()] Param ([String]$Server)
    Add-OZOTestCall "Get-ADRootDSE" $PSBoundParameters ""
    [PSCustomObject]@{ dnsHostName = $global:OZOTestState.Server }
}
Function Get-ADDomain {
    [CmdletBinding()] Param ([String]$Server)
    Add-OZOTestCall "Get-ADDomain" $PSBoundParameters ""
    # Name is the short name in a real domain too, which is why the script must use DNSRoot
    [PSCustomObject]@{ Name = "contoso"; DNSRoot = "contoso.com"; UsersContainer = "CN=Users,DC=contoso,DC=com" }
}
Function Get-ADOrganizationalUnit {
    [CmdletBinding()] Param ([String]$Server, [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()]$Identity)
    Add-OZOTestCall "Get-ADOrganizationalUnit" $PSBoundParameters $Identity
    Find-OZOTestObject "ou" $Identity
}
Function Get-ADComputer {
    [CmdletBinding()] Param ([String]$Server, [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()]$Identity)
    Add-OZOTestCall "Get-ADComputer" $PSBoundParameters $Identity
    Find-OZOTestObject "computer" $Identity
}
Function Get-ADGroup {
    [CmdletBinding()] Param ([String]$Server, [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()]$Identity)
    Add-OZOTestCall "Get-ADGroup" $PSBoundParameters $Identity
    Find-OZOTestObject "group" $Identity
}
Function Get-ADUser {
    [CmdletBinding()] Param ([String]$Server, [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()]$Identity)
    Add-OZOTestCall "Get-ADUser" $PSBoundParameters $Identity
    Find-OZOTestObject "user" $Identity
}
Function Get-ADObject {
    [CmdletBinding(DefaultParameterSetName = "Filter")] Param (
        [Parameter(Mandatory = $true, ParameterSetName = "Filter")]$Filter,
        [Parameter(Mandatory = $true, ParameterSetName = "LDAPFilter")][String]$LDAPFilter,
        [String]$SearchBase,
        [String]$Server
    )
    Add-OZOTestCall "Get-ADObject" $PSBoundParameters $SearchBase
    If ([String]$Filter -eq "*") {
        $global:OZOTestState.Container
    } ElseIf ($LDAPFilter -match '^\(&\(objectClass=contact\)\(name=(.+)\)\)$' -and $global:OZOTestState.Existing.Contains("contact:" + $Matches[1])) {
        [PSCustomObject]@{ Name = $Matches[1]; ObjectClass = "contact" }
    }
}
Function New-ADOrganizationalUnit {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][String]$Name, [String]$Path)
    Add-OZOTestCall "New-ADOrganizationalUnit" $PSBoundParameters $Name
    New-OZOTestObject "ou" ("OU=" + $Name + "," + $Path)
}
Function New-ADComputer {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][String]$Name, [String]$DisplayName, [Boolean]$Enabled, [String]$Path)
    Add-OZOTestCall "New-ADComputer" $PSBoundParameters $Name
    New-OZOTestObject "computer" $Name
}
Function New-ADObject {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][String]$Name, [Parameter(Mandatory = $true)][String]$Type, [String]$Path, [Hashtable]$OtherAttributes)
    Add-OZOTestCall "New-ADObject" $PSBoundParameters $Name
    New-OZOTestObject $Type $Name
}
Function New-ADGroup {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][String]$Name, [Parameter(Mandatory = $true)]$GroupScope, [String]$Path)
    Add-OZOTestCall "New-ADGroup" $PSBoundParameters $Name
    New-OZOTestObject "group" $Name
}
Function New-ADUser {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][String]$Name, [String]$SamAccountName, [String]$UserPrincipalName, [SecureString]$AccountPassword, [Boolean]$Enabled, [String]$Path, [String]$GivenName, [String]$Surname, [String]$DisplayName, [String]$Title, [String]$Division, [String]$EmployeeID, [Boolean]$PasswordNeverExpires, [Boolean]$PasswordNotRequired, [Switch]$PassThru)
    Add-OZOTestCall "New-ADUser" $PSBoundParameters $SamAccountName
    New-OZOTestObject "user" $SamAccountName
    # Without a password, assume the worst: the new account doesn't require one unless the caller says otherwise
    $NotRequired = If ($PSBoundParameters.ContainsKey("PasswordNotRequired")) { $PasswordNotRequired } Else { $null -eq $AccountPassword }
    $User = [PSCustomObject]@{ ObjectGUID = [Guid]::NewGuid(); SamAccountName = $SamAccountName; Enabled = $false; HasPassword = $false; PasswordNotRequired = $NotRequired }
    $global:OZOTestState.Users[[String]$User.ObjectGUID] = $User
    # The account already exists when the password is set, so a rejected password leaves it behind, disabled (seen on a real domain)
    If ($null -ne $AccountPassword) { Set-OZOTestPassword $User }
    If ($Enabled) { Enable-OZOTestUser $User }
    # The test can ask for no object, or an object with an empty GUID
    If ($PassThru -and $global:OZOTestState.Guids -eq "empty") {
        [PSCustomObject]@{ ObjectGUID = [Guid]::Empty }
    } ElseIf ($PassThru -and $global:OZOTestState.Guids -ne "none") {
        $User
    }
}
# The commands below take only a GUID, so a test fails if the script finds an account by its name
Function Set-ADAccountPassword {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][Guid]$Identity, [Switch]$Reset, [SecureString]$NewPassword)
    $User = Find-OZOTestUser $Identity
    Add-OZOTestCall "Set-ADAccountPassword" $PSBoundParameters $User.SamAccountName
    # Without -Reset, the real command wants the old password
    If ($Reset -eq $false -or $null -eq $NewPassword) { throw "The specified network password is not correct." }
    Set-OZOTestPassword $User
}
Function Set-ADUser {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][Guid]$Identity, [Boolean]$Enabled, [Boolean]$PasswordNotRequired)
    $User = Find-OZOTestUser $Identity
    Add-OZOTestCall "Set-ADUser" $PSBoundParameters $User.SamAccountName
    If ($PSBoundParameters.ContainsKey("PasswordNotRequired")) { $User.PasswordNotRequired = $PasswordNotRequired }
    If ($Enabled) { Enable-OZOTestUser $User }
}
Function Remove-ADUser {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][Guid]$Identity)
    $User = Find-OZOTestUser $Identity
    Add-OZOTestCall "Remove-ADUser" $PSBoundParameters $User.SamAccountName
    $global:OZOTestState.Users.Remove([String]$Identity)
    $null = $global:OZOTestState.Existing.Remove("user:" + $User.SamAccountName)
}
Function Add-ADGroupMember {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][String]$Identity, [Parameter(Mandatory = $true)]$Members)
    Add-OZOTestCall "Add-ADGroupMember" $PSBoundParameters ($Identity + "<" + $Members)
    $null = Find-OZOTestObject "group" $Identity
}
Function Move-ADObject {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$Identity, [Parameter(Mandatory = $true)][ValidateNotNullOrEmpty()][String]$TargetPath)
    Add-OZOTestCall "Move-ADObject" $PSBoundParameters $Identity
}

# GroupPolicy
Function Get-GPO {
    [CmdletBinding()] Param ([String]$Server, [String]$Name, [Switch]$All)
    Add-OZOTestCall "Get-GPO" $PSBoundParameters $Name
    ForEach ($Item in @($global:OZOTestState.Existing | Where-Object { $_ -like "gpo:*" })) {
        If ($All -or $Item -eq ("gpo:" + $Name)) { [PSCustomObject]@{ DisplayName = $Item.Substring(4) } }
    }
}
Function New-GPO {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][String]$Name)
    Add-OZOTestCall "New-GPO" $PSBoundParameters $Name
    New-OZOTestObject "gpo" $Name
    [PSCustomObject]@{ DisplayName = $Name }
}
Function New-GPLink {
    [CmdletBinding(SupportsShouldProcess = $true)] Param ([String]$Server, [Parameter(Mandatory = $true)][String]$Name, [Parameter(Mandatory = $true)][String]$Target)
    Add-OZOTestCall "New-GPLink" $PSBoundParameters ($Name + ">" + $Target)
    [PSCustomObject]@{ DisplayName = $Name }
}

# ImportExcel
# ConvertTo-OZOTestCell function; private; returns a cell value as the real Export-Excel (ImportExcel 7.8.10, Public/Export-Excel.ps1) would write it, in the same order of checks; -notcontains, because -ne on an array filters it
Function ConvertTo-OZOTestCell ($Value, [String[]]$NoHyperLinkConversion) {
    If ($null -eq $Value -or $Value -is [System.ValueType]) { return $Value }
    If ($Value -isnot [String]) { return $Value.ToString() }
    If ($Value.Length -gt 0 -and $Value[0] -eq '=') { return [PSCustomObject]@{ Formula = ($Value -replace '^=', '') } }
    If (@($NoHyperLinkConversion) -notcontains '*' -and [System.Uri]::IsWellFormedUriString($Value, [System.UriKind]::Absolute)) { return [PSCustomObject]@{ Hyperlink = $Value } }
    $Number = $null
    If ($Value -match '\d' -and [Double]::TryParse($Value, [System.Globalization.NumberStyles]::Any, [System.Globalization.NumberFormatInfo]::CurrentInfo, [Ref]$Number)) { return $Number }
    return $Value
}
Function Export-Excel {
    [CmdletBinding()] Param ([Parameter(ValueFromPipeline = $true)]$InputObject, [String]$WorksheetName, [String]$Path, [String[]]$NoHyperLinkConversion)
    Begin {
        # Refuse a path outside the tests' own folder, so no test can write a report anywhere else
        If ([System.IO.Path]::GetFullPath($Path).StartsWith($global:OZOTestState.SafeRoot + "\", [StringComparison]::OrdinalIgnoreCase) -eq $false) { throw ("Fake Export-Excel refused a path outside the test folder: " + $Path) }
        Add-OZOTestCall "Export-Excel" $PSBoundParameters $WorksheetName
        $Rows = [System.Collections.Generic.List[Object]]::new()
    }
    Process { If ($null -ne $InputObject) { $Rows.Add($InputObject) } }
    End {
        # Record each row cell by cell, as the real one writes it, and the text of each cell that arrived as an object rather than a string or a value, such as a StringBuilder, which the real one writes as plain text whatever it starts with
        $Literals = [System.Collections.Generic.List[String]]::new()
        $Cells = [System.Collections.Generic.List[Object]]::new()
        ForEach ($InputRow in $Rows) {
            $Row = [Ordered]@{}
            ForEach ($Property in $InputRow.PSObject.Properties) {
                If ($null -ne $Property.Value -and $Property.Value -isnot [String] -and $Property.Value -isnot [System.ValueType]) { $Literals.Add($Property.Value.ToString()) }
                $Row[$Property.Name] = ConvertTo-OZOTestCell -Value $Property.Value -NoHyperLinkConversion $NoHyperLinkConversion
            }
            $Cells.Add([PSCustomObject]$Row)
        }
        $global:OZOTestState.Sheets[$WorksheetName] = $Cells.ToArray()
        $global:OZOTestState.Literals[$WorksheetName] = $Literals.ToArray()
        If ($global:OZOTestState.NoReport -eq $false) { ConvertTo-Json -InputObject $global:OZOTestState.Sheets -Depth 5 | Set-Content -LiteralPath $Path -Confirm:$false }
    }
}

# OZO
Function Get-OZO8601Date {
    [CmdletBinding()] Param ([Switch]$Time)
    "20261209120000"
}

# OZOLogger; Write takes exactly two arguments, as the real class's method does, and in an interactive session writes
# errors and warnings to the console, where the global preferences can make them stop the caller
Class OZOTestLogger {
    [Void] Write([String]$Message, [String]$Level) {
        # A .NET exception, unlike one that PowerShell throws, only ends the statement that raised it
        If ($global:OZOTestState.LoggerBroken) { $null = [Guid]::Parse("broken logger") }
        $global:OZOTestState.Log.Add([PSCustomObject]@{ Level = $Level; Message = $Message })
        If ($global:OZOTestState.ConsoleErrors -and $Level -eq "Error") { Write-Error -Message $Message }
        If ($global:OZOTestState.ConsoleErrors -and $Level -eq "Warning") { Write-Warning -Message $Message }
    }
}
Function New-OZOLogger {
    [CmdletBinding()] Param ()
    [OZOTestLogger]::new()
}
