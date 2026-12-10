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
        $BuiltIns = @("ForEach-Object", "Format-Table", "Get-Command", "Get-Content", "Get-Location", "Join-Path", "Out-Host", "Out-Null", "Resolve-Path", "Select-Object", "Set-StrictMode", "Split-Path", "Test-Path", "Where-Object")
        $Called = @($script:CommandAsts | ForEach-Object { $_.GetCommandName() } | Sort-Object -Unique)
        $Called.Count | Should -BeGreaterThan 10
        @($Called | Where-Object { $Fakes -notcontains $_ -and $BuiltIns -notcontains $_ }) | Should -BeNullOrEmpty
        # A command called through a variable or an expression has no name, and would escape this check
        @($script:CommandAsts | Where-Object { $null -eq $_.GetCommandName() }).Count | Should -Be 0
    }
    It "never calls ConvertFrom-Json, because module logging would record the passwords in the text given to it" {
        @($script:CommandAsts | ForEach-Object { $_.GetCommandName() }) | Should -Not -Contain "ConvertFrom-Json"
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
    It "passes the run's domain controller to every ActiveDirectory and GroupPolicy command but the one that finds it" {
        $Names = @($script:OZOTestModules["ActiveDirectory"] + $script:OZOTestModules["GroupPolicy"] | Where-Object { $_ -ne "Get-ADRootDSE" })
        $Calls = @($script:CommandAsts | Where-Object { $Names -contains $_.GetCommandName() })
        $Calls.Count | Should -BeGreaterOrEqual $Names.Count
        ForEach ($Call in $Calls) { $Call.Extent.Text | Should -Match '-Server \$this\.Server ' }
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
        It "has no password in the example, so its users fail with a clear message and no account is made" {
            $Example = Get-Content -LiteralPath $script:ExamplePath -Raw | ConvertFrom-Json
            $Example.ADUsers.Count | Should -BeGreaterThan 2
            @($Example.ADUsers | Where-Object { $_.Password -cne "" }).Count | Should -Be 0
            $Run = Invoke-OZOScript (Get-Content -LiteralPath $script:ExamplePath -Raw) @{ PassThru = $true }
            $Run.ExitCode | Should -Be 1
            @($Run.Changes | Where-Object { $_.Command -like "*-ADUser" }).Count | Should -Be 0
            $Failed = @($Run.Output | Where-Object { $_.Success -eq $false })
            @($Failed | ForEach-Object { $_.ObjectType } | Sort-Object -Unique) | Should -Be @("User")
            $Failed.Count | Should -Be $Example.ADUsers.Count
            ForEach ($Row in $Failed) { $Row.Messages | Should -Be "The configuration entry has no Password" }
        }
        It "runs the example configuration, once it has passwords, without a failure" {
            $Example = Get-Content -LiteralPath $script:ExamplePath -Raw | ConvertFrom-Json
            ForEach ($User in $Example.ADUsers) { $User.Password = "x" }
            $Run = Invoke-OZOScript $Example @{ PassThru = $true }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            $Run.Output.Count | Should -BeGreaterThan 30
            # Nothing is skipped, so the example has no duplicate
            @($Run.Output | Where-Object { $_.Success -eq $false -or $_.Messages.Count -gt 0 }) | Should -BeNullOrEmpty
            ($Run.Changes | Where-Object { $_.Command -eq "New-ADObject" }).Target | Should -Be "Avery Example"
            @($Run.Changes | Where-Object { $_.Target -eq "IT Share Read<IT Share Modify" }).Count | Should -Be 1
            $Users = @($Run.Changes | Where-Object { $_.Command -eq "New-ADUser" })
            # Only the service account's password never expires
            @($Users | Where-Object { $_.Parameters["PasswordNeverExpires"] -eq $true } | ForEach-Object { $_.Target }) | Should -Be @("svc-backup")
            @($Users | Where-Object { $_.Parameters.ContainsKey("PasswordNeverExpires") }).Count | Should -Be $Users.Count
        }
        It "keeps every group that holds rights, and every account in one, in the example's Privileged OU" {
            $Example = Get-Content -LiteralPath $script:ExamplePath -Raw | ConvertFrom-Json
            $Privileged = "OU=Privileged,DC=contoso,DC=com"
            $RightsGroups = @($Example.ADGroups | Where-Object { $_.Name -match " (Delegates|Local Administrators)$" })
            $RightsGroups.Count | Should -Be 7
            @($RightsGroups.Path | Sort-Object -Unique) | Should -Be @("OU=Groups," + $Privileged)
            # Nothing is a member of a group that holds rights except an account in Privileged, and those belong to nothing else
            ForEach ($Group in $Example.ADGroups) { ForEach ($Parent in $Group.Groups) { $RightsGroups.Name | Should -Not -Contain $Parent } }
            ForEach ($Group in $RightsGroups) { @($Group.Groups).Count | Should -Be 0 }
            $Admins = @($Example.ADUsers | Where-Object { $_.Path -eq ("OU=Accounts," + $Privileged) })
            $Admins.Count | Should -BeGreaterThan 1
            ForEach ($Admin in $Admins) {
                $Admin.SamAccountName | Should -Match "^adm-"
                # The same person has an everyday account
                $Example.ADUsers.SamAccountName | Should -Contain ($Admin.SamAccountName -replace "^adm-", "")
                @($Admin.Groups).Count | Should -BeGreaterThan 0
                ForEach ($Group in $Admin.Groups) { $RightsGroups.Name | Should -Contain $Group }
            }
            ForEach ($User in @($Example.ADUsers | Where-Object { $_.Path -ne ("OU=Accounts," + $Privileged) -and $null -ne $_.PSObject.Properties["Groups"] })) {
                ForEach ($Group in $User.Groups) { $RightsGroups.Name | Should -Not -Contain $Group }
            }
            # No GPO is linked there, or on the domain, which it would inherit, because whoever edits it could take over the accounts
            @($Example.ADGroupPolicyObjects.Links | Where-Object { $_ -like ("*" + $Privileged) -or $_ -eq "DC=contoso,DC=com" }).Count | Should -Be 0
            # The domain's default objects don't go there
            ForEach ($Path in @($Example.ADDefaultObjectsOUs.Groups, $Example.ADDefaultObjectsOUs.Users)) { $Path | Should -Not -BeLike ("*" + $Privileged) }
        }
        It "makes every OU that the example uses" {
            $Example = Get-Content -LiteralPath $script:ExamplePath -Raw | ConvertFrom-Json
            $Places = @("DC=contoso,DC=com")
            ForEach ($OU in $Example.ADOrganizationalUnits) {
                # The parent comes first
                $Places | Should -Contain $OU.Path
                $Places += ("OU=" + $OU.Name + "," + $OU.Path)
            }
            $Used = @($Example.ADComputers.Path) + @($Example.ADContacts.Path) + @($Example.ADGroups.Path) + @($Example.ADUsers.Path) + @($Example.ADGroupPolicyObjects.Links) + @($Example.ADDefaultObjectsOUs.Groups, $Example.ADDefaultObjectsOUs.Users)
            $Used.Count | Should -BeGreaterThan 20
            ForEach ($Path in $Used) { $Places | Should -Contain $Path }
            # The example for OZO AD Manage Delegations uses this one
            $Places | Should -Contain "OU=Staging,OU=Workstations,DC=contoso,DC=com"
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
            # A path with wildcards would match this file instead
            [System.IO.File]::WriteAllText((Join-Path -Path $Folder -ChildPath "lab 1.json"), '{"ADGroups":[]}')
            $Run = Invoke-OZOScript '{}' @{ Configuration = (Join-Path -Path $Folder -ChildPath "lab [1].json") }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 1
        }
        It "fails on a list of two configurations, and changes nothing" {
            $Run = Invoke-OZOScript '[{"ADGroups":[{"Name":"A","Path":"DC=x","Scope":1}]},{"ADGroups":[]}]'
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            $Run.Changes.Count | Should -Be 0
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -BeLike "Invalid JSON in *config.json."
        }
        It "fails on an ADUserDefaults that is null" {
            $Run = Invoke-OZOScript '{"ADUserDefaults":null}'
            $Run.ExitCode | Should -Be 1
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -Be "ADUserDefaults must be a JSON object."
        }
        It "fails when the output folder is a file" {
            $Run = Invoke-OZOScript '{}' @{ OutDir = $script:ExamplePath }
            $Run.ExitCode | Should -Be 1
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -BeLike "Output directory * is invalid or inaccessible."
        }
        It "fails when the output folder isn't in the file system, even from that location" {
            Push-Location -LiteralPath "Registry::"
            Try {
                $Run = Invoke-OZOScript '{}' @{ OutDir = "Registry::HKEY_CURRENT_USER" }
            } Finally {
                Pop-Location
            }
            $Run.ExitCode | Should -Be 1
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -BeLike "Output directory * is invalid or inaccessible."
        }
        It "writes the report to a folder relative to the PowerShell location" {
            $Folder = New-OZOTestFolder -Configuration '{}'
            Push-Location -LiteralPath $Folder
            Try {
                $Run = Invoke-OZOScript @{ ADGroups = @(@{ Name = "A"; Path = "DC=x"; Scope = 1 }) } @{ OutDir = "." }
            } Finally {
                Pop-Location
            }
            $Run.ExitCode | Should -Be 0
            @(Get-ChildItem -LiteralPath $Folder -Filter "*.xlsx").Count | Should -Be 1
        }
        It "lets a calling script catch an unexpected exception, with exit code 1" {
            $global:OZOTestState.LoggerBroken = $true
            $Run = Invoke-OZOScript '{}' @{ PassThru = $true }
            $Run.Crash | Should -Not -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
        }
        It "lets a calling script catch an error that the operator's preferences made terminating" {
            $global:OZOTestState.ConsoleErrors = $true
            $OldError = $global:ErrorActionPreference
            Try {
                $global:ErrorActionPreference = "Stop"
                $Run = Invoke-OZOScript '{"ADUsers":[{"Password":"S3cret-Canary!"'
            } Finally {
                $global:ErrorActionPreference = $OldError
            }
            $Run.Crash | Should -Not -BeNullOrEmpty
            [String]$Run.Crash | Should -BeLike "Invalid JSON in *config.json."
            ($Run.Crash | Format-List -Property * -Force | Out-String) | Should -Not -Match "Canary"
        }
        It "reads a list of one configuration, as ConvertFrom-Json in PowerShell 7 did" {
            $Run = Invoke-OZOScript '[{"ADGroups":[{"Name":"A","Path":"DC=x","Scope":1}]}]'
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 1
        }
        It "reads <Label> as ConvertFrom-Json does" -ForEach @(
            @{ Label = "a date"; Text = '{"v":"2026-12-09T10:00:00Z"}' }
            @{ Label = "a whole number"; Text = '{"v":439938}' }
            @{ Label = "a large number"; Text = '{"v":12345678901234567890}' }
            @{ Label = "a key given twice"; Text = '{"v":"one","v":"two"}' }
            @{ Label = "a single quote"; Text = '{"v":"it\u0027s"}' }
        ) {
            $Expected = ($Text | ConvertFrom-Json).v
            # The division shows how each value was read, converted to text as the script does
            $Run = Invoke-OZOScript ('{"ADUsers":[{"SamAccountName":"m","Surname":"M","Path":"DC=x","Password":"p",' + $Text.Substring(1).Replace('"v"', '"Division"') + ']}')
            $Run.ExitCode | Should -Be 0
            $Run.Changes[0].Parameters.Division | Should -BeExactly ([String]$Expected)
        }
        It "fails on keys that differ only in case, as ConvertFrom-Json does" {
            $Run = Invoke-OZOScript '{"ADGroups":[],"adgroups":[]}'
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -BeLike "Invalid JSON in *config.json."
        }
        It "uses one domain controller for the whole run" {
            $global:OZOTestState.Container = $script:Container
            $global:OZOTestState.Failures["Set-ADUser"] = "denied"
            $Run = Invoke-OZOScript $script:Everything
            $Calls = @($Run.Calls | Where-Object { $_.Command -match '-(AD|GP)' -and $_.Command -ne "Get-ADRootDSE" })
            $Calls.Count | Should -BeGreaterThan 20
            @($Calls.Command) | Should -Contain "Remove-ADUser"
            @($Calls | Where-Object { $_.Parameters["Server"] -ne "dc1.contoso.com" }).Count | Should -Be 0
            @($Run.Calls | Where-Object { $_.Command -eq "Get-ADRootDSE" }).Count | Should -Be 1
        }
        It "changes nothing when <Label>" -ForEach @(
            @{ Label = "no domain controller can be found"; Server = "dc1"; Failures = @{ "Get-ADRootDSE" = "none found" }; Message = "none found" }
            @{ Label = "the domain controller has no name"; Server = ""; Failures = @{}; Message = "The domain controller's name is missing." }
        ) {
            $global:OZOTestState.Server = $Server
            $global:OZOTestState.Failures = $Failures
            $Run = Invoke-OZOScript $script:Everything
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            $Run.Changes.Count | Should -Be 0
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -Be ("Failed to get AD domain information with error " + $Message)
        }
        It "reads accented characters from a configuration saved as <Label>" -ForEach @(
            @{ Label = "UTF-8 without a BOM"; Encoding = [System.Text.UTF8Encoding]::new($false) }
            @{ Label = "UTF-8 with a BOM"; Encoding = [System.Text.UTF8Encoding]::new($true) }
            @{ Label = "UTF-16 with a BOM"; Encoding = [System.Text.UnicodeEncoding]::new($false, $true) }
        ) {
            $Name = "Zo" + [Char]0xEB + " " + [Char]0x4E2D
            $Folder = New-OZOTestFolder -Configuration '{}'
            $Path = Join-Path -Path $Folder -ChildPath "config.json"
            [System.IO.File]::WriteAllText($Path, ('{"ADGroups":[{"Name":"' + $Name + '","Path":"DC=x","Scope":1}]}'), $Encoding)
            $Run = Invoke-OZOScript '{}' @{ Configuration = $Path }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 1
            $Run.Changes[0].Target | Should -BeExactly $Name
        }
        It "reads a configuration that isn't valid UTF-8 as Get-Content does, so ANSI files still work in Windows PowerShell 5.1" {
            $Folder = New-OZOTestFolder -Configuration '{}'
            $Path = Join-Path -Path $Folder -ChildPath "config.json"
            # 0xEB is e with a diaeresis in Windows-1252, and followed by a space it isn't valid UTF-8
            [System.IO.File]::WriteAllBytes($Path, [System.Text.Encoding]::GetEncoding(28591).GetBytes('{"ADGroups":[{"Name":"Zo' + [Char]0xEB + ' X","Path":"DC=x","Scope":1}]}'))
            $Expected = (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json).ADGroups[0].Name
            # The control: Windows PowerShell reads the character right where the ANSI code page is Windows-1252
            If ($PSVersionTable.PSEdition -eq "Desktop" -and [System.Text.Encoding]::Default.CodePage -eq 1252) { $Expected | Should -BeExactly ("Zo" + [Char]0xEB + " X") }
            $Run = Invoke-OZOScript '{}' @{ Configuration = $Path }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 1
            $Run.Changes[0].Target | Should -BeExactly $Expected
        }
        It "reads a configuration that another program has open for writing" {
            $Folder = New-OZOTestFolder -Configuration @{ ADOrganizationalUnits = @(@{ Name = "A"; Path = "DC=x" }) }
            $Path = Join-Path -Path $Folder -ChildPath "config.json"
            $Stream = [System.IO.FileStream]::new($Path, "Open", "ReadWrite", "ReadWrite")
            Try {
                $Run = Invoke-OZOScript '{}' @{ Configuration = $Path }
            } Finally {
                $Stream.Dispose()
            }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 1
        }
        It "reads a configuration whose path is relative to the PowerShell location, or on a PowerShell drive" {
            $Folder = New-OZOTestFolder -Configuration @{ ADOrganizationalUnits = @(@{ Name = "A"; Path = "DC=x" }) }
            # U+00EB in UTF-8, so a fallback to Get-Content shows in Windows PowerShell 5.1
            [System.IO.File]::WriteAllText((Join-Path -Path $Folder -ChildPath "config.json"), ('{"ADGroups":[{"Name":"' + [Char]0xEB + '","Path":"DC=x","Scope":1}]}'))
            $null = New-PSDrive -Name OZOTest -PSProvider FileSystem -Root $Folder
            Push-Location -LiteralPath $Folder
            Try {
                ForEach ($Path in @(".\config.json", "OZOTest:\config.json")) {
                    Reset-OZOTestState
                    $Run = Invoke-OZOScript '{}' @{ Configuration = $Path }
                    $Run.Changes.Count | Should -Be 1 -Because $Path
                    $Run.Changes[0].Target | Should -BeExactly ([String][Char]0xEB) -Because $Path
                }
            } Finally {
                Pop-Location
                Remove-PSDrive -Name OZOTest
            }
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
        It "moves them after every group has been added to its parents" {
            $Run = Invoke-OZOScript $script:Everything
            $Commands = @($Run.Changes | ForEach-Object { $_.Command })
            $Commands | Should -Contain "Add-ADGroupMember"
            [Array]::LastIndexOf($Commands, "Add-ADGroupMember") | Should -BeLessThan ([Array]::IndexOf($Commands, "Move-ADObject"))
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
        It "fails when Export-Excel writes no file" {
            $global:OZOTestState.NoReport = $true
            $Run = Invoke-OZOScript $script:Everything
            $Run.ExitCode | Should -Be 1
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Message | Should -BeLike "Failed to write *.xlsx with error The file does not exist."
        }
        It "logs every result before the error when the report can't be written" {
            $global:OZOTestState.Failures["Export-Excel"] = "disk full"
            $global:OZOTestState.Failures["New-ADComputer"] = "denied"
            $Run = Invoke-OZOScript $script:Everything
            $Messages = @($Run.Log | ForEach-Object { $_.Level + ": " + $_.Message })
            $First = [Array]::IndexOf($Messages, "Information: Result: Organizational Unit OU=People,DC=contoso,DC=com succeeded")
            $First | Should -BeGreaterThan 0
            $Messages[$First..($First + 6)] | Should -Be @("Information: Result: Organizational Unit OU=People,DC=contoso,DC=com succeeded", "Information: Result: Computer client failed: Computer creation failed with error denied", "Information: Result: Contact Avery Example succeeded", "Information: Result: Group Child succeeded", "Information: Result: Group Parent succeeded", "Information: Result: Group Policy Object P succeeded", "Information: Result: User Mae Martinez succeeded")
            $Messages[$First + 7] | Should -BeLike "Error: Failed to write *disk full"
        }
        It "doesn't log the results when the report is written" {
            @((Invoke-OZOScript $script:Everything).Log | Where-Object { $_.Message -like "Result: *" }).Count | Should -Be 0
        }
        It "still reports, returns the results and exits with 1 when <Label> and the operator's preferences stop on every error and warning" -ForEach @(
            @{ Label = "a move fails"; Failures = @{ "Move-ADObject" = "denied" }; Errors = 2; Files = 1 }
            @{ Label = "the Users container can't be listed"; Failures = @{ "Get-ADObject|CN=Users,DC=contoso,DC=com" = "denied" }; Errors = 1; Files = 1 }
            @{ Label = "the report can't be written"; Failures = @{ "Export-Excel" = "disk full" }; Errors = 1; Files = 0 }
            @{ Label = "both fail"; Failures = @{ "Move-ADObject" = "denied"; "Export-Excel" = "disk full" }; Errors = 3; Files = 0 }
        ) {
            $global:OZOTestState.Container = $script:Container
            $global:OZOTestState.Failures = $Failures
            $global:OZOTestState.ConsoleErrors = $true
            $OldError = $global:ErrorActionPreference
            $OldWarning = $global:WarningPreference
            Try {
                $global:ErrorActionPreference = "Stop"
                $global:WarningPreference = "Stop"
                $Run = Invoke-OZOScript $script:Everything @{ PassThru = $true }
            } Finally {
                $global:ErrorActionPreference = $OldError
                $global:WarningPreference = $OldWarning
            }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            $Run.Output.Count | Should -Be 7
            $Run.Files.Count | Should -Be $Files
            @($Run.Log | Where-Object { $_.Level -eq "Error" }).Count | Should -Be $Errors
            $Run.Log[-1].Message | Should -Be "Process complete with errors."
            # Each message that couldn't be written to the console is shown another way
            Should -Invoke -CommandName Out-Host -Times $Errors -Exactly -ParameterFilter { [String]$PesterBoundParameters["InputObject"] -like "Failed to *" }
            Should -Invoke -CommandName Out-Host -Times 1 -Exactly -ParameterFilter { [String]$PesterBoundParameters["InputObject"] -eq "Process complete with errors." }
        }
        It "succeeds with nothing to do when the operator's preferences stop on every warning" {
            $global:OZOTestState.ConsoleErrors = $true
            $OldWarning = $global:WarningPreference
            Try {
                $global:WarningPreference = "Stop"
                $Run = Invoke-OZOScript '{}'
            } Finally {
                $global:WarningPreference = $OldWarning
            }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            $Run.Log[-1].Message | Should -Be "Process complete."
            Should -Invoke -CommandName Out-Host -Times 1 -Exactly -ParameterFilter { [String]$PesterBoundParameters["InputObject"] -eq "No objects were processed." }
        }
        It "writes no formula and no hyperlink to the report, but returns the text unchanged" {
            $global:OZOTestState.Failures["New-ADGroup"] = '=HYPERLINK("http://example.com")'
            $global:OZOTestState.Failures["Get-ADComputer"] = "lookup"
            $Run = Invoke-OZOScript @{ ADGroups = @(@{ Name = '=1+1'; Path = "DC=x"; Scope = 1 }); ADComputers = @(@{ ComputerName = "a=b"; Path = "DC=x" }) } @{ PassThru = $true }
            $Run.Sheets["Groups"][0]."Group Name" | Should -BeExactly "'=1+1"
            $Run.Sheets["Computers"][0]."Computer Name" | Should -BeExactly "a=b"
            @($Run.Output | ForEach-Object { $_.Name }) | Should -Be @("a=b", "=1+1")
            $Exports = @($Run.Calls | Where-Object { $_.Command -eq "Export-Excel" })
            $Exports.Count | Should -Be 6
            @($Exports | Where-Object { $_.Parameters["NoHyperLinkConversion"] -ne "*" }).Count | Should -Be 0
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
            @($Run.Changes | ForEach-Object { $_.Command } | Sort-Object -Unique) | Should -Be @($script:OZOTestChanges | Where-Object { $_ -ne "Remove-ADUser" } | Sort-Object)
        }
        It "still fails on an invalid configuration" {
            (Invoke-OZOScript '{' @{ WhatIf = $true }).ExitCode | Should -Be 1
        }
    }

    Context "Confirm" {
        It "changes nothing, and says so, when the operator declines everything" {
            $Run = Invoke-OZOConfirm $script:Everything -Default "N" -Container $script:Container
            $Run.Errors | Should -BeNullOrEmpty
            # Seven objects, two moves and the report
            $Run.Prompts.Count | Should -Be 10
            $Run.Changes.Count | Should -Be 0
            $Run.Files.Count | Should -Be 0
            @($Run.Calls | Where-Object { $_ -like "Export-Excel*" }).Count | Should -Be 0
            @($Run.Output | ForEach-Object { $_.Messages -join "; " }) | Should -Be @("Organizational Unit creation declined", "Computer creation declined", "Contact creation declined", "Group creation declined", "Group creation declined", "Group Policy Object creation declined", "User creation declined")
            @($Run.Output | Where-Object { $_.Success -eq $false }).Count | Should -Be 0
        }
        It "changes everything when the operator accepts everything, with one prompt for each change" {
            $Run = Invoke-OZOConfirm $script:Everything -Container $script:Container
            $Run.Errors | Should -BeNullOrEmpty
            # Seven objects, a link, two group members, two moves and the report
            $Run.Prompts.Count | Should -Be 13
            # A user takes three commands
            $Run.Changes.Count | Should -Be 14
            $Run.Files.Count | Should -Be 1
            @($Run.Output | Where-Object { $_.Messages.Count -gt 0 }).Count | Should -Be 0
        }
        It "doesn't add a declined user to its groups" {
            $Run = Invoke-OZOConfirm $script:Everything -Answers "YYYYYYYN"
            $Run.Prompts[7] | Should -Match "Create User"
            $Run.Output[6].Messages | Should -Be @("User creation declined")
            @($Run.Changes | Where-Object { $_ -like "*-ADUser|*" }).Count | Should -Be 0
            @($Run.Changes | Where-Object { $_ -like "Add-ADGroupMember|*" }) | Should -Be @("Add-ADGroupMember|Parent<Child")
            $Run.Files.Count | Should -Be 1
        }
        It "fails only the row whose prompt can't be answered" {
            $Run = Invoke-OZOConfirm $script:Everything -Answers "YYYYYYYXX"
            @($Run.Output | Where-Object { $_.Success -eq $false } | ForEach-Object { $_.ObjectType + " " + $_.Name }) | Should -Be @("Group Child", "User Mae Martinez")
            $Run.Output[3].Messages[0] | Should -BeLike "Asking for approval failed with error *no answer*"
            $Run.Output[6].Messages[0] | Should -BeLike "Asking for approval failed with error *no answer*"
            @($Run.Changes | Where-Object { $_ -match 'ADUser|^Add-ADGroupMember' }).Count | Should -Be 0
            $Run.Files.Count | Should -Be 1
        }
        It "doesn't link a declined GPO" {
            $Run = Invoke-OZOConfirm $script:Everything -Answers "YYYYYN"
            $Run.Output[5].Messages | Should -Be @("Group Policy Object creation declined")
            @($Run.Changes | Where-Object { $_ -like "New-GP*" }).Count | Should -Be 0
        }
        It "counts a declined link or group member as a success, with a message" {
            $Run = Invoke-OZOConfirm $script:Everything -Answers "YYYYYYNYNN"
            $Run.Prompts.Count | Should -Be 11
            @($Run.Changes | Where-Object { $_ -match '^(Add-ADGroupMember|New-GPLink)' }).Count | Should -Be 0
            @($Run.Output | ForEach-Object { $_.Messages -join "; " }) | Should -Be @("", "", "", "Adding to the Parent group declined", "", "Linking to OU=A,DC=x declined", "Adding to the Parent group declined")
            @($Run.Output | Where-Object { $_.Success -eq $false }).Count | Should -Be 0
        }
    }

    Context "Passwords" {
        It "never shows a password when <Label>" -ForEach @(
            @{ Label = "the run succeeds"; Json = '{"ADUsers":[{"SamAccountName":"m","Surname":"M","Path":"DC=x","Password":"S3cret-Canary!"}]}'; Failure = $null }
            @{ Label = "the user can't be created"; Json = '{"ADUsers":[{"SamAccountName":"m","Surname":"M","Path":"DC=x","Password":"S3cret-Canary!"}]}'; Failure = "New-ADUser" }
            @{ Label = "the password is rejected"; Json = '{"ADUsers":[{"SamAccountName":"m","Surname":"M","Path":"DC=x","Password":"S3cret-Canary!"}]}'; Failure = "Set-ADAccountPassword" }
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
        It "gives no command a password as text when <Label>" -ForEach @(
            @{ Label = "the JSON is invalid"; Text = '{"ADUsers":[{"SamAccountName":"m","Password":"S3cret-Canary!"]}'; Log = "Invalid JSON in *" }
            @{ Label = "the file isn't valid UTF-8"; Text = '{"ADUsers":[{"SamAccountName":"m","Surname":"' + [Char]0xEB + ' M","Path":"DC=x","Password":"S3cret-Canary!"}]}'; Log = "Process complete." }
            @{ Label = "the file isn't valid UTF-8 or JSON"; Text = '{"ADUsers":[{"SamAccountName":"' + [Char]0xEB + ' ","Password":"S3cret-Canary!"]}'; Log = "Invalid JSON in *" }
        ) {
            $Folder = New-OZOTestFolder -Configuration '{}'
            $Splat = @{ Configuration = (Join-Path -Path $Folder -ChildPath "config.json"); OutDir = $Folder }
            [System.IO.File]::WriteAllBytes($Splat.Configuration, [System.Text.Encoding]::GetEncoding(28591).GetBytes($Text))
            $TracePath = Join-Path -Path $Folder -ChildPath "trace.txt"
            Assert-OZOTestSafe
            Trace-Command -Name ParameterBinding -FilePath $TracePath -Expression { $null = & $script:ScriptPath @Splat }
            @($global:OZOTestState.Log | Where-Object { $_.Message -like $Log }).Count | Should -Be 1
            $Trace = Get-Content -LiteralPath $TracePath -Raw
            $Trace | Should -Match "Get-ADRootDSE"
            $Trace | Should -Not -Match "Canary"
        }
        It "gives no command a password as text, so module logging can't record it" {
            $Folder = New-OZOTestFolder -Configuration @{ ADGroups = @(@{ Name = "G"; Path = "DC=x"; Scope = 1 }); ADUsers = @((New-OZOTestUser -Extra @{ Groups = @("G"); PasswordNeverExpires = $true }), (New-OZOTestUser -SamAccountName "two" -Extra @{ Password = @("S3cret-Canary!") })) }
            $TracePath = Join-Path -Path $Folder -ChildPath "trace.txt"
            $Splat = @{ Configuration = (Join-Path -Path $Folder -ChildPath "config.json"); OutDir = $Folder }
            Assert-OZOTestSafe
            # The trace holds every argument that PowerShell binds to a command, which is what module logging records
            Trace-Command -Name ParameterBinding -FilePath $TracePath -Expression { $null = & $script:ScriptPath @Splat }
            $Trace = Get-Content -LiteralPath $TracePath -Raw
            $Trace | Should -Match "mmartinez"
            $Trace | Should -Match "Set-ADAccountPassword"
            $Trace | Should -Not -Match "Canary"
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
            [System.Net.NetworkCredential]::new("", $Run.Changes[1].Parameters.NewPassword).Password | Should -BeExactly "12345678"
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
        $Run.Changes.Count | Should -Be 12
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
    It "exits with 1 when an unexpected exception stops it" {
        $Run = Invoke-OZOChild '{"ADUsers":[{"Password":"S3cret-Canary!"}]}' -State @{ LoggerBroken = $true }
        $Run.ExitCode | Should -Be 1
        $Run.Text | Should -Match "Guid"
        $Run.Text | Should -Not -Match "Canary"
        # It stopped there
        $Run.Calls.Count | Should -Be 0
    }
    It "exits with 1, after trying every row, when -Confirm can't read an answer (<Label>)" -ForEach @(
        @{ Label = "the input ends"; Splat = @{ InputText = @(); HostArguments = @() } }
        @{ Label = "the session isn't interactive"; Splat = @{} }
    ) {
        $Run = Invoke-OZOChild $script:Everything -Arguments @("-Confirm") -State @{ Container = $script:Container } @Splat
        $Run.ExitCode | Should -Be 1
        $Run.Changes.Count | Should -Be 0
        $Run.Files.Count | Should -Be 0
        # The last row and the moves were reached
        $Run.Calls | Should -Contain "Get-ADUser|mmartinez"
        $Run.Calls | Should -Contain "Get-ADObject|CN=Users,DC=contoso,DC=com"
        $Run.Text | Should -Not -Match "Canary"
    }
    It "leaves the caller's exit code and session alone when a script whose name ends in .ps1 runs it (<_>)" -ForEach @("wrapper.ps1", "my-ozo-ad-manage-directory-objects.ps1") {
        $Folder = New-OZOTestFolder -Configuration '{'
        $Wrapper = Join-Path -Path $Folder -ChildPath $_
        Set-Content -LiteralPath $Wrapper -Value ("& '" + $script:ScriptPath + "' -Configuration '" + $Folder + "\config.json' -OutDir '" + $Folder + "'; 'after ' + `$LASTEXITCODE")
        $Text = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $Wrapper 2>&1 | ForEach-Object { [String]$_ })
        $LASTEXITCODE | Should -Be 0
        $Text | Should -Contain "after 1"
    }
    It "doesn't end a session that reads its commands from the input" {
        $Folder = New-OZOTestFolder -Configuration '{'
        $InputText = @(("& '" + $script:ScriptPath + "' -Configuration '" + $Folder + "\config.json' -OutDir '" + $Folder + "'"), "", "'STILL ' + 'HERE ' + `$LASTEXITCODE", "")
        $Text = @($InputText | & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -Command - 2>&1 | ForEach-Object { [String]$_ })
        $Text -join "`n" | Should -Match "STILL HERE 1"
    }
    It "doesn't end a session started with <_>" -ForEach @("-NoExit", "-noe") {
        $Run = Invoke-OZOChild '{' -HostArguments @($_) -InputText @("'STILL ' + 'HERE'", "")
        $Run.Text | Should -Match "STILL HERE"
    }
    It "keeps exit 1, without ending the session, when another command runs it" {
        $Folder = New-OZOTestFolder -Configuration '{'
        $Command = "& '" + $script:ScriptPath + "' -Configuration '" + $Folder + "\config.json' -OutDir '" + $Folder + "'; 'after ' + `$LASTEXITCODE"
        $Text = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $Command 2>&1 | ForEach-Object { [String]$_ })
        $Text | Should -Contain "after 1"
    }
    It "gives a caller that doesn't catch anything exit code 1, and lets it carry on, when an unexpected exception stops it" {
        $Folder = New-OZOTestFolder -Configuration '{}'
        $StateFile = Join-Path -Path $Folder -ChildPath "state.json"
        ConvertTo-Json -InputObject @{ Existing = @(); Failures = @{}; SafeRoot = $script:Root; CallFile = $null; Container = @(); LoggerBroken = $true } | Set-Content -LiteralPath $StateFile
        $Command = "& '" + $script:ScriptPath + "' -Configuration '" + $Folder + "\config.json' -OutDir '" + $Folder + "'; 'after ' + `$LASTEXITCODE"
        $env:OZO_TEST_STATE = $StateFile
        Try {
            $Text = @(& (Get-Process -Id $PID).Path -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $Command 2>&1 | ForEach-Object { [String]$_ })
        } Finally {
            $env:OZO_TEST_STATE = $null
        }
        $Text | Should -Contain "after 1"
    }
    It "finds the default configuration file in the script's folder, where Windows PowerShell 5.1 left the path empty" {
        $Run = Invoke-OZOChild @{ ADGroups = @(@{ Name = "A"; Path = "DC=x"; Scope = 1 }) } -DefaultConfiguration
        $Run.ExitCode | Should -Be 0 -Because $Run.Text
        $Run.Changes | Should -Be @("New-ADGroup|A")
    }
}
