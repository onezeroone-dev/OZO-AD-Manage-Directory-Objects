# Parameters
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The fake modules and the tests share one fake directory; it is removed in AfterAll.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It.')]
Param ()

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestSupport.ps1")
    Initialize-OZOTest
    # Set a configuration with one of everything
    $script:Everything = @{
        ADOrganizationalUnits = @(@{ Name = "People"; Path = "DC=contoso,DC=com" })
        ADComputers           = @(@{ ComputerName = "client"; Path = "DC=x" })
        ADContacts            = @(@{ FirstName = "Avery"; LastName = "Example"; EmailAddress = "a@contoso.com"; Path = "DC=x" })
        ADGroups              = @(@{ Name = "Child"; Path = "DC=x"; Scope = 1; Groups = @("Parent") }, @{ Name = "Parent"; Path = "DC=x"; Scope = 1 })
        ADGroupPolicyObjects  = @(@{ Name = "P"; Links = @("OU=A,DC=x") })
        ADUsers               = @((New-OZOTestUser -Extra @{ Groups = @("Parent") }))
        ADDefaultObjectsOUs   = @{ Users = "OU=Domain Users,DC=contoso,DC=com"; Groups = "OU=Domain Groups,DC=contoso,DC=com" }
    }
    # Set the contents of the Users container
    $script:Container = @(
        [PSCustomObject]@{ DistinguishedName = "CN=Users,DC=contoso,DC=com"; ObjectClass = "container" }
        [PSCustomObject]@{ DistinguishedName = "CN=Guest,CN=Users,DC=contoso,DC=com"; ObjectClass = "user" }
        [PSCustomObject]@{ DistinguishedName = "CN=DnsAdmins,CN=Users,DC=contoso,DC=com"; ObjectClass = "group" }
    )
    # Parse the script
    $script:Tokens = $null
    $script:ParseErrors = $null
    $script:Ast = [System.Management.Automation.Language.Parser]::ParseFile($script:ScriptPath, [ref]$script:Tokens, [ref]$script:ParseErrors)
    $script:Text = Get-Content -LiteralPath $script:ScriptPath -Raw
    $script:CommandAsts = @($script:Ast.FindAll({ Param ($Node) $Node -is [System.Management.Automation.Language.CommandAst] }, $true))
}

AfterAll {
    Remove-OZOTest
}

Describe "Safeguards" {
    It "calls no command that is neither a fake nor an allowed built-in" {
        $Fakes = @($script:OZOTestModules.Values | ForEach-Object { $_ })
        $BuiltIns = @("ConvertFrom-Json", "ForEach-Object", "Format-Table", "Get-Content", "Get-Location", "Join-Path", "Out-Host", "Out-Null", "Resolve-Path", "Select-Object", "Set-StrictMode", "Split-Path", "Test-Path", "Where-Object")
        $Called = @($script:CommandAsts | ForEach-Object { $_.GetCommandName() } | Sort-Object -Unique)
        $Called.Count | Should -BeGreaterThan 10
        @($Called | Where-Object { $Fakes -notcontains $_ -and $BuiltIns -notcontains $_ }) | Should -BeNullOrEmpty
        # A command called through a variable or an expression has no name, and would escape this check
        @($script:CommandAsts | Where-Object { $null -eq $_.GetCommandName() }).Count | Should -Be 0
    }
    It "refuses to run the script when a command isn't the fake" {
        Remove-Module -Name GroupPolicy -Force
        Try {
            { Assert-OZOTestSafe } | Should -Throw "*Get-GPO is not the fake command*"
        } Finally {
            Import-Module -Name (Join-Path -Path $script:ModuleRoot -ChildPath "GroupPolicy\GroupPolicy.psd1") -Global -Force
        }
    }
}

Describe "Script file" {
    It "parses without errors" {
        $script:ParseErrors | Should -BeNullOrEmpty
    }
    It "has only printable ASCII characters and CRLF line endings: <_>" -ForEach @("ozo-ad-manage-directory-objects.ps1", "ozo-ad-manage-directory-objects-EXAMPLE.json") {
        $Content = [System.IO.File]::ReadAllText((Join-Path -Path (Split-Path -Path $script:ScriptPath) -ChildPath $_))
        $Content.Length | Should -BeGreaterThan 100
        $Content | Should -Not -Match '[^\x20-\x7E\r\n]'
        $Content | Should -Not -Match '(?<!\r)\n|\r(?!\n)'
    }
    It "keeps its GUID and is version 1.0.0" {
        $script:Text | Should -Match '(?m)^    \.GUID 87eaa283-5e8b-4265-a025-ce1f5791491b\r?$'
        $script:Text | Should -Match '(?m)^    \.VERSION 1\.0\.0\r?$'
    }
    It "has the copyright line" {
        $script:Text | Should -Match ('(?m)^    \.COPYRIGHT ' + [Regex]::Escape('Copyright (C) 2025-2026 Andy Lievertz. Released under the GNU General Public License, version 2 only (GPL-2.0-only).') + '\r?$')
    }
    It "requires Windows PowerShell 5.1 and the modules it uses, and nothing else" {
        $script:Ast.ScriptRequirements.RequiredPSVersion | Should -Be ([Version]"5.1")
        $Modules = @($script:Ast.ScriptRequirements.RequiredModules | Sort-Object -Property Name | ForEach-Object { ($_.Name + " " + $_.Version).Trim() })
        $Modules -join "," | Should -Be "ActiveDirectory,GroupPolicy,ImportExcel 7.8.10,OZO 1.9.1,OZOLogger 1.2.1"
        # Every version is a minimum, so a newer module is fine
        @($script:Ast.ScriptRequirements.RequiredModules | Where-Object { $null -ne $_.RequiredVersion -or $null -ne $_.MaximumVersion }).Count | Should -Be 0
        @($script:Text -split '\r?\n' | Where-Object { $_ -like "#Requires*" }) | Should -Be @('#Requires -Version 5.1', '#Requires -Modules ActiveDirectory,GroupPolicy,@{ModuleName="ImportExcel";ModuleVersion="7.8.10"},@{ModuleName="OZO";ModuleVersion="1.9.1"},@{ModuleName="OZOLogger";ModuleVersion="1.2.1"}')
    }
    It "lists only the modules that aren't on the PowerShell Gallery as external, or Install-Script wouldn't install the others" {
        $script:Text | Should -Match '(?m)^    \.EXTERNALMODULEDEPENDENCIES ActiveDirectory,GroupPolicy\r?$'
    }
    It "keeps the Configuration and OutDir parameters, adds PassThru, and never asks for confirmation by default" {
        @($script:Ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) | Should -Be @("Configuration", "OutDir", "PassThru")
        $Binding = $script:Ast.ParamBlock.Attributes | Where-Object { $_.TypeName.Name -eq "CmdletBinding" }
        $Binding.Extent.Text | Should -Not -Match 'ConfirmImpact'
    }
    It "passes -ErrorAction Stop to every fake command that can fail, so Catch sees non-terminating errors" {
        $Checked = @($script:OZOTestModules.Values | ForEach-Object { $_ } | Where-Object { @("New-OZOLogger", "Get-OZO8601Date") -notcontains $_ })
        $Calls = @($script:CommandAsts | Where-Object { $Checked -contains $_.GetCommandName() })
        $Calls.Count | Should -BeGreaterOrEqual $Checked.Count
        ForEach ($Call in $Calls) { $Call.Extent.Text | Should -Match '-ErrorAction Stop' }
    }
    It "passes -Confirm:`$false to every change, so -Confirm prompts once" {
        $Calls = @($script:CommandAsts | Where-Object { $script:OZOTestChanges -contains $_.GetCommandName() })
        $Calls.Count | Should -Be $script:OZOTestChanges.Count
        ForEach ($Call in $Calls) { $Call.Extent.Text | Should -Match '-Confirm:\$false' }
    }
    It "has help for every parameter" {
        $Help = Get-Help -Name $script:ScriptPath -Full
        $Help.Synopsis | Should -Match "Active Directory"
        ForEach ($Name in @("Configuration", "OutDir", "PassThru", "WhatIf", "Confirm")) {
            $Parameter = $Help.parameters.parameter | Where-Object { $_.name -eq $Name }
            ($Parameter.description | Out-String).Trim() | Should -Not -BeNullOrEmpty -Because $Name
        }
        @($Help.examples.example).Count | Should -BeGreaterOrEqual 3
        ($Help.alertSet | Out-String -Width 4096).Trim() | Should -Match 'for details\.$'
    }
}

Describe "Process" {
    BeforeEach {
        Reset-OZOTestState
        Mock -CommandName Out-Host -MockWith { }
    }

    Context "Configuration and environment" {
        It "runs the example configuration without a failure" {
            $Run = Invoke-OZOScript (Get-Content -LiteralPath $script:ExamplePath -Raw) @{ PassThru = $true }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            $Run.Output.Count | Should -BeGreaterThan 30
            # Nothing is skipped, so the example has no duplicate
            @($Run.Output | Where-Object { $_.Success -eq $false -or $_.Messages.Count -gt 0 }) | Should -BeNullOrEmpty
            ($Run.Changes | Where-Object { $_.Command -eq "New-ADObject" }).Target | Should -Be "Avery Example"
            @($Run.Changes | Where-Object { $_.Target -like "*<IT AD Delegates" }).Count | Should -Be 6
            $Users = @($Run.Changes | Where-Object { $_.Command -eq "New-ADUser" })
            @($Users | Where-Object { $_.Parameters["PasswordNeverExpires"] -eq $true }).Count | Should -Be 1
            @($Users | Where-Object { $_.Parameters.ContainsKey("PasswordNeverExpires") }).Count | Should -Be 3
        }
        It "shows both forms of PasswordNeverExpires and the fictional contact in the example" {
            $Example = Get-Content -LiteralPath $script:ExamplePath -Raw | ConvertFrom-Json
            $Example.ADUserDefaults.PasswordNeverExpires | Should -BeOfType [Boolean]
            $Example.ADContacts[0].EmailAddress | Should -Be "aexample@contoso.com"
            $Example.ADContacts[0].TelephoneNumber | Should -Be "+1-206-555-0100"
        }
        It "warns, and succeeds, when the configuration has nothing to do" {
            $Run = Invoke-OZOScript '{}'
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            $Run.Files.Count | Should -Be 0
            ($Run.Log | Where-Object { $_.Message -eq "No objects were processed." }).Level | Should -Be "Warning"
            $Run.Log[-1].Message | Should -Be "Process complete."
        }
        It "fails on <Label>" -ForEach @(
            @{ Label = "invalid JSON"; Json = '{"ADUsers":[' }
            @{ Label = "an empty file"; Json = '' }
            @{ Label = "a JSON array"; Json = '[1,2]' }
            @{ Label = "JSON text"; Json = '"text"' }
        ) {
            $Run = Invoke-OZOScript $Json
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -BeLike "Invalid JSON in *config.json."
            $Run.Log[-1].Message | Should -Be "Process complete with errors."
        }
        It "fails when the configuration file doesn't exist" {
            $Run = Invoke-OZOScript '{}' @{ Configuration = (Join-Path -Path $script:Root -ChildPath "missing.json") }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -BeLike "Could not read configuration file *missing.json."
        }
        It "reads a configuration whose path has brackets" {
            $Folder = New-OZOTestFolder -Configuration @{ ADOrganizationalUnits = @(@{ Name = "A"; Path = "DC=x" }) } -FileName "lab [1].json"
            $Run = Invoke-OZOScript '{}' @{ Configuration = (Join-Path -Path $Folder -ChildPath "lab [1].json") }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 1
        }
        It "fails, and changes nothing, when the output folder doesn't exist" {
            $Run = Invoke-OZOScript $script:Everything @{ OutDir = (Join-Path -Path $script:Root -ChildPath "missing") }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            $Run.Changes.Count | Should -Be 0
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -BeLike "Output directory *missing is invalid or inaccessible."
        }
        It "logs an error, changes nothing and doesn't crash when the domain can't be reached" {
            $global:OZOTestState.Failures["Get-ADDomain"] = "Unable to find a default server"
            $Run = Invoke-OZOScript $script:Everything
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            $Run.Changes.Count | Should -Be 0
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -Be "Failed to get AD domain information with error Unable to find a default server"
        }
    }

    Context "Default objects" {
        BeforeEach {
            $global:OZOTestState.Container = $script:Container
        }
        It "moves users and groups to their OUs" {
            $Run = Invoke-OZOScript @{ ADDefaultObjectsOUs = @{ Users = "OU=U"; Groups = "OU=G" } }
            $Run.ExitCode | Should -Be 0
            @($Run.Changes | ForEach-Object { $_.Target + " > " + $_.Parameters.TargetPath }) | Should -Be @("CN=Guest,CN=Users,DC=contoso,DC=com > OU=U", "CN=DnsAdmins,CN=Users,DC=contoso,DC=com > OU=G")
        }
        It "moves nothing when the configuration has <Label>" -ForEach @(
            @{ Label = "no ADDefaultObjectsOUs"; Json = '{}' }
            @{ Label = "a null ADDefaultObjectsOUs"; Json = '{"ADDefaultObjectsOUs":null}' }
            @{ Label = "an empty ADDefaultObjectsOUs"; Json = '{"ADDefaultObjectsOUs":{}}' }
            @{ Label = "empty values"; Json = '{"ADDefaultObjectsOUs":{"Users":"","Groups":null}}' }
        ) {
            $Run = Invoke-OZOScript $Json
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 0
        }
        It "moves only the kind that has a key: <Key>" -ForEach @(@{ Key = "Users"; Expected = "CN=Guest,*" }, @{ Key = "Groups"; Expected = "CN=DnsAdmins,*" }) {
            $Run = Invoke-OZOScript @{ ADDefaultObjectsOUs = @{ $Key = "OU=T" } }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 1
            $Run.Changes[0].Target | Should -BeLike $Expected
        }
        It "logs a move that fails, moves the rest, writes the report and fails the run" {
            $global:OZOTestState.Failures["Move-ADObject|CN=Guest,CN=Users,DC=contoso,DC=com"] = "denied"
            $Run = Invoke-OZOScript $script:Everything
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -BeLike "Failed to move CN=Guest,*denied"
            @($Run.Changes | Where-Object { $_.Command -eq "Move-ADObject" }).Count | Should -Be 2
            $Run.Files.Count | Should -Be 1
        }
        It "logs a failure to list the Users container, and fails the run" {
            $global:OZOTestState.Failures["Get-ADObject|CN=Users,DC=contoso,DC=com"] = "denied"
            $Run = Invoke-OZOScript @{ ADDefaultObjectsOUs = @{ Users = "OU=U" } }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -BeLike "Failed to list the objects*denied"
        }
    }

    Context "Report and results" {
        It "keeps the report's name, sheets and columns" {
            $Run = Invoke-OZOScript $script:Everything
            $Run.ExitCode | Should -Be 0
            $Run.Files.Name | Should -Be "20261209120000-ozo-ad-manage-directory-objects.xlsx"
            @(($Run.Calls | Where-Object { $_.Command -eq "Export-Excel" }).Target) | Should -Be @("Computers", "Contacts", "Groups", "GPOs", "OUs", "Users")
            ForEach ($Pair in @(@("Computers", "Computer Name"), @("Contacts", "Contact Name"), @("Groups", "Group Name"), @("GPOs", "GPO Name"), @("OUs", "OU"), @("Users", "User Name"))) {
                @($Run.Sheets[$Pair[0]][0].PSObject.Properties.Name) | Should -Be @($Pair[1], "Success", "Messages") -Because $Pair[0]
            }
            $Run.Sheets["Users"][0]."User Name" | Should -Be "Mae Martinez"
        }
        It "writes a sheet for a kind with no objects" {
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser)) }
            $Run.Sheets.ContainsKey("Computers") | Should -BeTrue
            $Run.Sheets["Computers"].Count | Should -Be 0
        }
        It "joins several messages with a semicolon" {
            $Run = Invoke-OZOScript @{ ADUsers = @(@{ Surname = "A" }) }
            $Run.Sheets["Users"][0].Messages | Should -Be "The configuration entry has no SamAccountName; The configuration entry has no Password; The configuration entry has no Path"
        }
        It "fails when the report can't be written" {
            $global:OZOTestState.Failures["Export-Excel"] = "disk full"
            $Run = Invoke-OZOScript $script:Everything
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -BeLike "Failed to write *.xlsx with error disk full"
        }
        It "writes nothing to the pipeline by default" {
            (Invoke-OZOScript $script:Everything).Output.Count | Should -Be 0
        }
        It "writes one result for each entry with -PassThru, even when the run fails" {
            $global:OZOTestState.Failures["New-ADUser"] = "denied"
            $Run = Invoke-OZOScript $script:Everything @{ PassThru = $true }
            $Run.ExitCode | Should -Be 1
            @($Run.Output | ForEach-Object { $_.ObjectType + ":" + $_.Name + ":" + $_.Success }) | Should -Be @("Organizational Unit:OU=People,DC=contoso,DC=com:True", "Computer:client:True", "Contact:Avery Example:True", "Group:Child:True", "Group:Parent:True", "Group Policy Object:P:True", "User:Mae Martinez:False")
            $Run.Output[0].PSObject.TypeNames[0] | Should -Be "OZOADObjectResult"
            @($Run.Output[0].PSObject.Properties.Name) | Should -Be @("ObjectType", "Name", "Success", "Messages")
            , $Run.Output[6].Messages | Should -BeOfType [String[]]
            $Run.Output[6].Messages[0] | Should -Be "User creation failed with error denied"
        }
        It "writes no result with -PassThru when the configuration is invalid" {
            (Invoke-OZOScript '{' @{ PassThru = $true }).Output.Count | Should -Be 0
        }
    }

    Context "WhatIf" {
        It "changes nothing, writes no report, and says what each row would do" {
            $global:OZOTestState.Container = $script:Container
            $Run = Invoke-OZOScript $script:Everything @{ WhatIf = $true; PassThru = $true }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 0
            @($Run.Calls | Where-Object { $_.Command -eq "Export-Excel" }).Count | Should -Be 0
            $Run.Files.Count | Should -Be 0
            # The lookups still run
            @($Run.Calls | Where-Object { $_.Command -like "Get-AD*" }).Count | Should -BeGreaterThan 5
            @($Run.Output | ForEach-Object { $_.Messages -join "; " }) | Should -Be @("Organizational Unit would be created", "Computer would be created", "Contact would be created", "Group would be created; Would be added to the Parent group", "Group would be created", "Group Policy Object would be created; Would be linked to OU=A,DC=x", "User would be created; Would be added to the Parent group")
        }
        It "makes the same changes without -WhatIf, so the test above can fail" {
            $global:OZOTestState.Container = $script:Container
            $Run = Invoke-OZOScript $script:Everything
            @($Run.Changes | ForEach-Object { $_.Command } | Sort-Object -Unique) | Should -Be @($script:OZOTestChanges | Sort-Object)
        }
        It "still fails on an invalid configuration" {
            (Invoke-OZOScript '{' @{ WhatIf = $true }).ExitCode | Should -Be 1
        }
    }

    Context "Passwords" {
        It "never shows a password when <Label>" -ForEach @(
            @{ Label = "the run succeeds"; Json = '{"ADUsers":[{"SamAccountName":"m","Surname":"M","Path":"DC=x","Password":"S3cret-Canary!"}]}'; Failure = $null }
            @{ Label = "the user can't be created"; Json = '{"ADUsers":[{"SamAccountName":"m","Surname":"M","Path":"DC=x","Password":"S3cret-Canary!"}]}'; Failure = "New-ADUser" }
            @{ Label = "the lookup fails"; Json = '{"ADUsers":[{"SamAccountName":"m","Surname":"M","Path":"DC=x","Password":"S3cret-Canary!"}]}'; Failure = "Get-ADUser" }
            @{ Label = "the JSON is invalid after the password"; Json = '{"ADUsers":[{"SamAccountName":"m","Password":"S3cret-Canary!"]}'; Failure = $null }
            @{ Label = "the password isn't quoted"; Json = '{"ADUsers":[{"SamAccountName":"m","Password":S3cret-Canary!}]}'; Failure = $null }
            @{ Label = "the password is a list"; Json = '{"ADUsers":[{"SamAccountName":"m","Surname":"M","Path":"DC=x","Password":["S3cret-Canary!","x"]}]}'; Failure = $null }
            @{ Label = "the password is an object"; Json = '{"ADUsers":[{"SamAccountName":"m","Surname":"M","Path":"DC=x","Password":{"S3cret-Canary!":"S3cret-Canary!"}}]}'; Failure = $null }
            @{ Label = "PasswordNeverExpires is invalid"; Json = '{"ADUsers":[{"SamAccountName":"m","Password":"S3cret-Canary!","PasswordNeverExpires":"S3cret-Canary!"}]}'; Failure = $null }
        ) {
            If ($null -ne $Failure) { $global:OZOTestState.Failures[$Failure] = "failed" }
            $Run = Invoke-OZOScript $Json @{ PassThru = $true }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.Log.Count | Should -BeGreaterThan 1
            $Shown = (ConvertTo-Json -InputObject @($Run.Log.ToArray(), $Run.Output, $Run.Sheets) -Depth 6)
            $Shown | Should -Match "Process complete"
            $Shown | Should -Not -Match "Canary"
        }
        It "refuses a password that isn't text" {
            $Run = Invoke-OZOScript '{"ADUsers":[{"SamAccountName":"m","Surname":"M","Path":"DC=x","Password":["a","b"]}]}'
            $Run.ExitCode | Should -Be 1
            $Run.Changes.Count | Should -Be 0
            $Run.Sheets["Users"][0].Messages | Should -Be "The configuration entry's Password isn't text"
        }
        It "accepts a password that is a number, as 0.0.2 did" {
            $Run = Invoke-OZOScript '{"ADUsers":[{"SamAccountName":"m","Surname":"M","Path":"DC=x","Password":12345678}]}'
            $Run.ExitCode | Should -Be 0
            [System.Net.NetworkCredential]::new("", $Run.Changes[0].Parameters.AccountPassword).Password | Should -BeExactly "12345678"
        }
    }
}

Describe "Child process" {
    BeforeEach {
        Reset-OZOTestState
    }
    It "exits with 0 when every row succeeds" {
        $Run = Invoke-OZOChild $script:Everything
        $Run.ExitCode | Should -Be 0 -Because $Run.Text
        $Run.Changes.Count | Should -Be 10
        $Run.Files.Count | Should -Be 1
    }
    It "exits with 0 when every object already exists" {
        $Run = Invoke-OZOChild @{ ADGroups = @(@{ Name = "A"; Path = "DC=x"; Scope = 1 }) } -State @{ Existing = @("group:A") }
        $Run.ExitCode | Should -Be 0 -Because $Run.Text
        $Run.Changes.Count | Should -Be 0
        $Run.Files.Count | Should -Be 1
    }
    It "exits with 1, after writing the report, when a row fails" {
        $Run = Invoke-OZOChild $script:Everything -State @{ Failures = @{ "New-ADComputer" = "denied" } }
        $Run.ExitCode | Should -Be 1
        $Run.Files.Count | Should -Be 1
        $Run.Text | Should -Not -Match "Canary"
    }
    It "exits with 1 when <Label>" -ForEach @(
        @{ Label = "the JSON is invalid"; Json = '{"ADUsers":[{"Password":"S3cret-Canary!"'; Failures = @{} }
        @{ Label = "the domain can't be reached"; Json = '{}'; Failures = @{ "Get-ADDomain" = "down" } }
        @{ Label = "the report can't be written"; Json = '{"ADGroups":[{"Name":"A","Path":"DC=x","Scope":1}]}'; Failures = @{ "Export-Excel" = "disk full" } }
    ) {
        $Run = Invoke-OZOChild $Json -State @{ Failures = $Failures }
        $Run.ExitCode | Should -Be 1
        # The script ran: a script that PowerShell refuses to load also exits with 1
        $Run.Calls | Should -Contain "Get-ADDomain|"
        $Run.Text | Should -Not -Match "Canary"
    }
    It "exits with 0 and changes nothing with -WhatIf" {
        $Run = Invoke-OZOChild $script:Everything -Arguments @("-WhatIf")
        $Run.ExitCode | Should -Be 0 -Because $Run.Text
        $Run.Text | Should -Match "What if: "
        $Run.Calls | Should -Contain "Get-ADUser|mmartinez"
        $Run.Changes.Count | Should -Be 0
        $Run.Files.Count | Should -Be 0
    }
    It "keeps exit 1, without ending the session, when another command runs it" {
        $Folder = New-OZOTestFolder -Configuration '{'
        $Command = "& '" + $script:ScriptPath + "' -Configuration '" + $Folder + "\config.json' -OutDir '" + $Folder + "'; 'after ' + `$LASTEXITCODE"
        $Text = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $Command 2>&1 | ForEach-Object { [String]$_ })
        $Text | Should -Contain "after 1"
    }
    It "finds the default configuration file in the script's folder, where Windows PowerShell 5.1 left the path empty" {
        $Run = Invoke-OZOChild @{ ADGroups = @(@{ Name = "A"; Path = "DC=x"; Scope = 1 }) } -DefaultConfiguration
        $Run.ExitCode | Should -Be 0 -Because $Run.Text
        $Run.Changes | Should -Be @("New-ADGroup|A")
    }
}
