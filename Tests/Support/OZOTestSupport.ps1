<#
    .SYNOPSIS
    Support functions for the OZO-AD-Manage-Directory-Objects unit tests.
    .DESCRIPTION
    Dot-source this script in a BeforeAll block, then call Initialize-OZOTest there, Reset-OZOTestState in BeforeEach and Remove-OZOTest in AfterAll.

    The tests run the script file itself, #Requires lines included, against fake modules that Initialize-OZOTest writes under the Pester TestDrive. Five safeguards keep a test from reaching a real domain: the support script and the runner refuse an elevated session; module autoloading is off while the tests run, so a command with no fake fails instead of loading the real module; Invoke-OZOScript refuses to run unless every fake command is the one PowerShell would call; a test checks that the script calls no command that isn't a fake or an allowed built-in; and the fake Export-Excel refuses any path outside the TestDrive.
#>

# Parameters
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The fake modules and the tests share one fake directory; it is removed in AfterAll.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification = 'Test helpers; they change only test state and the TestDrive.')]
Param ()

# Determine if the session is elevated
If ((New-Object -TypeName Security.Principal.WindowsPrincipal -ArgumentList ([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -eq $true) {
    # Session is elevated; throw, so no test runs where a fake that failed to load could reach a real domain
    throw "Run the unit tests in a session that isn't elevated. They use fake modules and never need Administrator rights."
}

# List the fake modules and their commands
$script:OZOTestModules = [Ordered]@{
    ActiveDirectory = @("Get-ADRootDSE", "Get-ADDomain", "Get-ADOrganizationalUnit", "Get-ADComputer", "Get-ADGroup", "Get-ADUser", "Get-ADObject", "New-ADOrganizationalUnit", "New-ADComputer", "New-ADObject", "New-ADGroup", "New-ADUser", "Set-ADAccountPassword", "Set-ADUser", "Remove-ADUser", "Add-ADGroupMember", "Move-ADObject")
    GroupPolicy     = @("Get-GPO", "New-GPO", "New-GPLink")
    ImportExcel     = @("Export-Excel")
    OZO             = @("Get-OZO8601Date")
    OZOLogger       = @("New-OZOLogger")
}
# List the commands that change the directory
$script:OZOTestChanges = @($script:OZOTestModules.Values | ForEach-Object { $_ } | Where-Object { $_ -match '^(New|Add|Move|Set|Remove)-' -and $_ -ne "New-OZOLogger" })

# Initialize-OZOTest function
Function Initialize-OZOTest {
    # Set the paths
    $script:ScriptPath = (Resolve-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath "..\..\ozo-ad-manage-directory-objects.ps1")).ProviderPath
    $script:ExamplePath = (Resolve-Path -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath "..\..\ozo-ad-manage-directory-objects-EXAMPLE.json")).ProviderPath
    $script:Root = (Get-Item -LiteralPath $TestDrive).FullName
    $script:ModuleRoot = Join-Path -Path $script:Root -ChildPath "Modules"
    # Write the fake modules
    ForEach ($Name in $script:OZOTestModules.Keys) {
        $Folder = Join-Path -Path $script:ModuleRoot -ChildPath $Name
        $null = New-Item -ItemType Directory -Path $Folder -Force
        Copy-Item -LiteralPath (Join-Path -Path $PSScriptRoot -ChildPath "OZOTestFakes.psm1") -Destination (Join-Path -Path $Folder -ChildPath ($Name + ".psm1"))
        New-ModuleManifest -Path (Join-Path -Path $Folder -ChildPath ($Name + ".psd1")) -RootModule ($Name + ".psm1") -ModuleVersion "99.0.0" -FunctionsToExport $script:OZOTestModules[$Name] -CompatiblePSEditions Desktop, Core
    }
    # Put the fake modules first, turn autoloading off and load them
    $script:OldModulePath = $env:PSModulePath
    $script:OldAutoLoading = Get-Variable -Name PSModuleAutoLoadingPreference -Scope Global -ValueOnly -ErrorAction SilentlyContinue
    $env:PSModulePath = $script:ModuleRoot + ";" + $env:PSModulePath
    Import-Module -Name Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility, Microsoft.PowerShell.Security
    $global:PSModuleAutoLoadingPreference = "None"
    Reset-OZOTestState
    ForEach ($Name in $script:OZOTestModules.Keys) {
        Import-Module -Name (Join-Path -Path $script:ModuleRoot -ChildPath ($Name + "\" + $Name + ".psd1")) -Global -Force
    }
}

# Remove-OZOTest function
Function Remove-OZOTest {
    Remove-Module -Name @($script:OZOTestModules.Keys) -Force -ErrorAction SilentlyContinue
    $env:PSModulePath = $script:OldModulePath
    # Determine if the preference was set before the tests
    If ($null -eq $script:OldAutoLoading) {
        Remove-Variable -Name PSModuleAutoLoadingPreference -Scope Global -ErrorAction SilentlyContinue
    } Else {
        $global:PSModuleAutoLoadingPreference = $script:OldAutoLoading
    }
    Remove-Variable -Name OZOTestState -Scope Global -ErrorAction SilentlyContinue
}

# Reset-OZOTestState function
Function Reset-OZOTestState {
    # Existing holds "class:name" for each object in the fake directory, Users holds each user that the script created, by GUID, Rejected holds the SamAccountName of each user whose password must be rejected, Guids is "none" or "empty" for a New-ADUser that returns no object or no GUID, Server is the domain controller that answers, ConsoleErrors makes the logger write errors and warnings to the console, LoggerBroken makes it raise a .NET exception, NoReport makes Export-Excel write no file, Failures holds an error message for each "command" or "command|target" that must fail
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
        Container = @()
        SafeRoot  = $script:Root
        CallFile  = $null
    }
}

# Assert-OZOTestSafe function; throws if PowerShell would call anything but a fake
Function Assert-OZOTestSafe {
    ForEach ($Name in $script:OZOTestModules.Keys) {
        ForEach ($Command in $script:OZOTestModules[$Name]) {
            $Found = Get-Command -Name $Command -ErrorAction SilentlyContinue
            If ($null -eq $Found -or $null -eq $Found.Module -or $Found.Module.ModuleBase.StartsWith($script:ModuleRoot + "\", [StringComparison]::OrdinalIgnoreCase) -eq $false) {
                throw ("Refusing to run the script: " + $Command + " is not the fake command.")
            }
        }
    }
}

# New-OZOTestFolder function; writes a configuration to a new folder under the TestDrive and returns the folder
Function New-OZOTestFolder ([Object]$Configuration, [String]$FileName = "config.json") {
    $Folder = Join-Path -Path $script:Root -ChildPath ("run-" + [Guid]::NewGuid().Guid)
    $null = New-Item -ItemType Directory -Path $Folder
    # A string is written as it is; anything else is written as JSON
    $Text = If ($Configuration -is [String]) { $Configuration } Else { ConvertTo-Json -InputObject $Configuration -Depth 10 }
    Set-Content -LiteralPath (Join-Path -Path $Folder -ChildPath $FileName) -Value $Text
    return $Folder
}

# Invoke-OZOScript function; runs the script in this session and returns what happened
Function Invoke-OZOScript ([Object]$Configuration, [Hashtable]$Arguments = @{}) {
    Assert-OZOTestSafe
    $Folder = New-OZOTestFolder -Configuration $Configuration
    $Splat = @{ Configuration = (Join-Path -Path $Folder -ChildPath "config.json"); OutDir = $Folder }
    ForEach ($Key in $Arguments.Keys) { $Splat[$Key] = $Arguments[$Key] }
    $Output = @()
    $Crash = $null
    $global:LASTEXITCODE = 0
    Try {
        $Output = @(& $script:ScriptPath @Splat)
    } Catch {
        # The script must never throw; the tests check that Crash is empty
        $Crash = $_
    }
    return [PSCustomObject]@{
        ExitCode = $global:LASTEXITCODE
        Crash    = $Crash
        Output   = $Output
        Calls    = $global:OZOTestState.Calls
        Changes  = @($global:OZOTestState.Calls | Where-Object { $script:OZOTestChanges -contains $_.Command })
        Log      = $global:OZOTestState.Log
        Sheets   = $global:OZOTestState.Sheets
        Files    = @(Get-ChildItem -LiteralPath $Folder -Filter "*.xlsx")
    }
}

# Invoke-OZOChild function; runs a copy of the script with -File in a new process of the same PowerShell and returns what happened. InputText is sent to the process, which reads it only if the script or the session asks; HostArguments go to PowerShell itself
Function Invoke-OZOChild ([Object]$Configuration, [String[]]$Arguments = @(), [Hashtable]$State = @{}, [Switch]$DefaultConfiguration, [String[]]$InputText, [String[]]$HostArguments = @("-NonInteractive")) {
    Assert-OZOTestSafe
    $Folder = New-OZOTestFolder -Configuration $Configuration -FileName "ozo-ad-manage-directory-objects.json"
    $Copy = Join-Path -Path $Folder -ChildPath "ozo-ad-manage-directory-objects.ps1"
    Copy-Item -LiteralPath $script:ScriptPath -Destination $Copy
    $Saved = @{ Existing = @(); Failures = @{}; SafeRoot = $script:Root; CallFile = (Join-Path -Path $Folder -ChildPath "calls.txt"); Container = @(); LoggerBroken = $false }
    ForEach ($Key in $State.Keys) { $Saved[$Key] = $State[$Key] }
    $StateFile = Join-Path -Path $Folder -ChildPath "state.json"
    ConvertTo-Json -InputObject $Saved -Depth 5 | Set-Content -LiteralPath $StateFile
    $Launch = @("-NoProfile", "-ExecutionPolicy", "Bypass") + $HostArguments + @("-File", $Copy, "-OutDir", $Folder)
    If ($DefaultConfiguration -eq $false) { $Launch += @("-Configuration", (Join-Path -Path $Folder -ChildPath "ozo-ad-manage-directory-objects.json")) }
    $Launch += $Arguments
    $env:OZO_TEST_STATE = $StateFile
    Try {
        $Exe = (Get-Process -Id $PID).Path
        $Text = @(If ($PSBoundParameters.ContainsKey("InputText")) { $InputText | & $Exe @Launch 2>&1 } Else { & $Exe @Launch 2>&1 }) | ForEach-Object { [String]$_ }
        $Text = @($Text) -join "`n"
        $ExitCode = $LASTEXITCODE
    } Finally {
        $env:OZO_TEST_STATE = $null
    }
    $Calls = @(If (Test-Path -LiteralPath $Saved.CallFile) { Get-Content -LiteralPath $Saved.CallFile })
    return [PSCustomObject]@{
        ExitCode = $ExitCode
        Text     = $Text
        Calls    = $Calls
        Changes  = @($Calls | Where-Object { $script:OZOTestChanges -contains ($_ -split '\|')[0] })
        Files    = @(Get-ChildItem -LiteralPath $Folder -Filter "*.xlsx")
    }
}

# Invoke-OZOConfirm function; runs the script with -Confirm and -PassThru in a new runspace of this process, answers its prompts and returns what happened. Answers holds Y, N, or X for an answer that can't be read, for each prompt, in order; every prompt after those is answered Default
Function Invoke-OZOConfirm ([Object]$Configuration, [String]$Answers = "", [String]$Default = "Y", [Object[]]$Container = @()) {
    Assert-OZOTestSafe
    If ($null -eq ('OZOTestConfirmHost' -as [Type])) {
        Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Collections.ObjectModel; using System.Globalization; using System.Management.Automation; using System.Management.Automation.Host; using System.Security;
public class OZOTestConfirmUI : PSHostUserInterface {
    public Queue<char> Answers = new Queue<char>(); public char Default = 'N'; public List<string> Prompts = new List<string>();
    public override PSHostRawUserInterface RawUI { get { return null; } }
    public override int PromptForChoice(string caption, string message, Collection<ChoiceDescription> choices, int defaultChoice) { Prompts.Add(message); char answer = Answers.Count > 0 ? Answers.Dequeue() : Default; if (answer == 'X') { throw new InvalidOperationException("no answer"); } return answer == 'Y' ? 0 : 2; }
    public override Dictionary<string, PSObject> Prompt(string caption, string message, Collection<FieldDescription> descriptions) { throw new NotSupportedException(); }
    public override PSCredential PromptForCredential(string caption, string message, string userName, string targetName) { throw new NotSupportedException(); }
    public override PSCredential PromptForCredential(string caption, string message, string userName, string targetName, PSCredentialTypes types, PSCredentialUIOptions options) { throw new NotSupportedException(); }
    public override string ReadLine() { throw new NotSupportedException(); }
    public override SecureString ReadLineAsSecureString() { throw new NotSupportedException(); }
    public override void Write(string value) { }
    public override void Write(ConsoleColor foreground, ConsoleColor background, string value) { }
    public override void WriteLine(string value) { }
    public override void WriteErrorLine(string value) { }
    public override void WriteDebugLine(string value) { }
    public override void WriteProgress(long sourceId, ProgressRecord record) { }
    public override void WriteVerboseLine(string value) { }
    public override void WriteWarningLine(string value) { }
}
public class OZOTestConfirmHost : PSHost {
    public OZOTestConfirmUI ConfirmUI = new OZOTestConfirmUI(); private Guid id = Guid.NewGuid();
    public override CultureInfo CurrentCulture { get { return CultureInfo.CurrentCulture; } }
    public override CultureInfo CurrentUICulture { get { return CultureInfo.CurrentUICulture; } }
    public override Guid InstanceId { get { return id; } }
    public override string Name { get { return "OZOTestConfirmHost"; } }
    public override PSHostUserInterface UI { get { return ConfirmUI; } }
    public override Version Version { get { return new Version(1, 0); } }
    public override void EnterNestedPrompt() { }
    public override void ExitNestedPrompt() { }
    public override void NotifyBeginApplication() { }
    public override void NotifyEndApplication() { }
    public override void SetShouldExit(int exitCode) { }
}
'@
    }
    $Folder = New-OZOTestFolder -Configuration $Configuration
    $Saved = @{ Existing = @(); Failures = @{}; SafeRoot = $script:Root; CallFile = (Join-Path -Path $Folder -ChildPath "calls.txt"); Container = $Container; LoggerBroken = $false }
    $StateFile = Join-Path -Path $Folder -ChildPath "state.json"
    ConvertTo-Json -InputObject $Saved -Depth 5 | Set-Content -LiteralPath $StateFile
    $ConfirmHost = [OZOTestConfirmHost]::new()
    ForEach ($Answer in $Answers.ToCharArray()) { $ConfirmHost.ConfirmUI.Answers.Enqueue($Answer) }
    $ConfirmHost.ConfirmUI.Default = [Char]$Default
    $Runspace = [RunspaceFactory]::CreateRunspace($ConfirmHost)
    $Shell = [PowerShell]::Create()
    $env:OZO_TEST_STATE = $StateFile
    Try {
        $Runspace.Open()
        $Shell.Runspace = $Runspace
        # Only the fake modules can be loaded: the real ones would come later in the path, and the #Requires lines find these first
        $null = $Shell.AddCommand($script:ScriptPath).AddParameter("Configuration", (Join-Path -Path $Folder -ChildPath "config.json")).AddParameter("OutDir", $Folder).AddParameter("Confirm").AddParameter("PassThru")
        $Output = @($Shell.Invoke())
        $Errors = @($Shell.Streams.Error)
    } Finally {
        $env:OZO_TEST_STATE = $null
        $Shell.Dispose()
        $Runspace.Dispose()
    }
    $Calls = @(If (Test-Path -LiteralPath $Saved.CallFile) { Get-Content -LiteralPath $Saved.CallFile })
    return [PSCustomObject]@{
        Output  = $Output
        Errors  = $Errors
        Prompts = @($ConfirmHost.ConfirmUI.Prompts)
        Calls   = $Calls
        Changes = @($Calls | Where-Object { $script:OZOTestChanges -contains ($_ -split '\|')[0] })
        Files   = @(Get-ChildItem -LiteralPath $Folder -Filter "*.xlsx")
    }
}

# New-OZOTestUser function; returns a user entry, with any keys in Extra added
Function New-OZOTestUser ([String]$SamAccountName = "mmartinez", [Hashtable]$Extra = @{}) {
    $User = @{ SamAccountName = $SamAccountName; GivenName = "Mae"; Surname = "Martinez"; Password = "S3cret-Canary!"; Path = "OU=People,DC=contoso,DC=com" }
    ForEach ($Key in $Extra.Keys) { $User[$Key] = $Extra[$Key] }
    return $User
}
