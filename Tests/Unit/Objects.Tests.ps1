# Parameters
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The fake modules and the tests share one fake directory; it is removed in AfterAll.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It.')]
Param ()

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestSupport.ps1")
    Initialize-OZOTest
}

AfterAll {
    Remove-OZOTest
}

Describe "Objects" {
    BeforeEach {
        Reset-OZOTestState
        Mock -CommandName Out-Host -MockWith { }
    }

    Context "Organizational units" {
        It "creates an OU with today's parameters" {
            $Run = Invoke-OZOScript @{ ADOrganizationalUnits = @(@{ Name = "People"; Path = "DC=contoso,DC=com" }) }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 1
            $Run.Changes[0].Command | Should -Be "New-ADOrganizationalUnit"
            $Run.Changes[0].Parameters.Name | Should -Be "People"
            $Run.Changes[0].Parameters.Path | Should -Be "DC=contoso,DC=com"
            $Run.Sheets["OUs"][0].OU | Should -Be "OU=People,DC=contoso,DC=com"
        }
        It "skips an existing OU with a message, as a success" {
            $null = $global:OZOTestState.Existing.Add("ou:OU=People,DC=contoso,DC=com")
            $Run = Invoke-OZOScript @{ ADOrganizationalUnits = @(@{ Name = "People"; Path = "DC=contoso,DC=com" }) }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 0
            $Run.Sheets["OUs"][0].Success | Should -BeTrue
            $Run.Sheets["OUs"][0].Messages | Should -Be "Organizational Unit already exists; skipping"
        }
        It "looks up an OU whose name has special characters by its escaped distinguished name, and creates it by its own name" {
            $Run = Invoke-OZOScript @{ ADOrganizationalUnits = @(@{ Name = 'Sales, "EMEA"'; Path = "DC=contoso,DC=com" }) }
            $Run.Sheets["OUs"][0].OU | Should -Be 'OU=Sales\, \"EMEA\",DC=contoso,DC=com'
            ($Run.Calls | Where-Object { $_.Command -eq "Get-ADOrganizationalUnit" }).Target | Should -Be 'OU=Sales\, \"EMEA\",DC=contoso,DC=com'
            $Run.Changes[0].Parameters.Name | Should -Be 'Sales, "EMEA"'
        }
    }

    Context "Names that need escaping" {
        It "escapes the OU name <Name> at its ends" -ForEach @(
            @{ Name = "#1"; Expected = 'OU=\#1,DC=x' }
            @{ Name = " A"; Expected = 'OU=\ A,DC=x' }
            @{ Name = "A "; Expected = 'OU=A\ ,DC=x' }
        ) {
            (Invoke-OZOScript @{ ADOrganizationalUnits = @(@{ Name = $Name; Path = "DC=x" }) }).Sheets["OUs"][0].OU | Should -BeExactly $Expected
        }
    }

    Context "Computers" {
        It "creates a computer, where 0.0.2 crashed" {
            $Run = Invoke-OZOScript @{ ADComputers = @(@{ ComputerName = "client"; Path = "OU=Workstations,DC=contoso,DC=com" }) }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            ($Run.Calls | Where-Object { $_.Command -eq "Get-ADComputer" }).Target | Should -Be "client"
            $Run.Changes.Count | Should -Be 1
            $Run.Changes[0].Parameters.Name | Should -Be "client"
            $Run.Changes[0].Parameters.DisplayName | Should -Be "client"
            $Run.Changes[0].Parameters.Enabled | Should -BeTrue
            $Run.Changes[0].Parameters.Path | Should -Be "OU=Workstations,DC=contoso,DC=com"
            $Run.Sheets["Computers"][0]."Computer Name" | Should -Be "client"
        }
        It "skips an existing computer" {
            $null = $global:OZOTestState.Existing.Add("computer:client")
            $Run = Invoke-OZOScript @{ ADComputers = @(@{ ComputerName = "client"; Path = "OU=Workstations,DC=contoso,DC=com" }) }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 0
            $Run.Sheets["Computers"][0].Messages | Should -Be "Computer already exists; skipping"
        }
    }

    Context "Contacts" {
        It "creates a contact with today's attributes" {
            $Run = Invoke-OZOScript @{ ADContacts = @(@{ FirstName = "Avery"; LastName = "Example"; EmailAddress = "aexample@contoso.com"; TelephoneNumber = "+1-206-555-0100"; Path = "OU=C,DC=contoso,DC=com" }) }
            $Run.ExitCode | Should -Be 0
            $Parameters = $Run.Changes[0].Parameters
            $Parameters.Name | Should -Be "Avery Example"
            $Parameters.Type | Should -Be "contact"
            $Parameters.OtherAttributes.Count | Should -Be 3
            $Parameters.OtherAttributes.DisplayName | Should -Be "Avery Example"
            $Parameters.OtherAttributes.Mail | Should -Be "aexample@contoso.com"
            $Parameters.OtherAttributes.TelephoneNumber | Should -Be "+1-206-555-0100"
        }
        It "leaves out missing optional attributes" {
            $Run = Invoke-OZOScript @{ ADContacts = @(@{ FirstName = "Avery"; LastName = "Example"; Path = "OU=C,DC=contoso,DC=com" }) }
            $Run.ExitCode | Should -Be 0
            @($Run.Changes[0].Parameters.OtherAttributes.Keys) | Should -Be @("DisplayName")
        }
        It "skips an existing contact" {
            $null = $global:OZOTestState.Existing.Add("contact:Avery Example")
            $Run = Invoke-OZOScript @{ ADContacts = @(@{ FirstName = "Avery"; LastName = "Example"; Path = "OU=C,DC=contoso,DC=com" }) }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 0
            $Run.Sheets["Contacts"][0].Messages | Should -Be "Contact already exists; skipping"
        }
        It "escapes the characters that are special in an LDAP filter" {
            $Run = Invoke-OZOScript @{ ADContacts = @(@{ FirstName = 'A*\'; LastName = "O'Brien (Ext)"; Path = "OU=C,DC=contoso,DC=com" }) }
            ($Run.Calls | Where-Object { $_.Command -eq "Get-ADObject" }).Parameters.LDAPFilter | Should -Be "(&(objectClass=contact)(name=A\2a\5c O'Brien \28Ext\29))"
        }
    }

    Context "Groups" {
        It "creates a group with today's parameters" {
            $Run = Invoke-OZOScript @{ ADGroups = @(@{ Name = "A"; Path = "OU=G,DC=contoso,DC=com"; Scope = 1; Groups = @() }) }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 1
            $Run.Changes[0].Parameters.GroupScope | Should -Be 1
            $Run.Changes[0].Parameters.Path | Should -Be "OU=G,DC=contoso,DC=com"
        }
        It "creates a domain local group, whose Scope is 0" {
            $Run = Invoke-OZOScript @{ ADGroups = @(@{ Name = "A"; Path = "DC=x"; Scope = 0 }) }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 1
            $Run.Changes[0].Parameters.GroupScope | Should -Be 0
        }
        It "nests a group in a parent that comes later in the file" {
            $Run = Invoke-OZOScript @{ ADGroups = @(@{ Name = "Child"; Path = "DC=x"; Scope = 1; Groups = @("Parent") }, @{ Name = "Parent"; Path = "DC=x"; Scope = 1 }) }
            $Run.ExitCode | Should -Be 0
            @($Run.Changes | ForEach-Object { $_.Command + " " + $_.Target }) | Should -Be @("New-ADGroup Child", "New-ADGroup Parent", "Add-ADGroupMember Parent<Child")
        }
        It "honours the parents of a duplicate entry" {
            $Run = Invoke-OZOScript @{ ADGroups = @(@{ Name = "Child"; Path = "DC=x"; Scope = 1 }, @{ Name = "Parent"; Path = "DC=x"; Scope = 1 }, @{ Name = "child"; Path = "DC=x"; Scope = 1; Groups = @("Parent") }) }
            $Run.ExitCode | Should -Be 0
            @($Run.Changes | Where-Object { $_.Command -eq "Add-ADGroupMember" }).Count | Should -Be 1
            $Run.Sheets["Groups"][2].Messages | Should -Be "Group already exists; skipping"
        }
        It "leaves a group that existed before the run alone, its parents included" {
            $null = $global:OZOTestState.Existing.Add("group:Child")
            $null = $global:OZOTestState.Existing.Add("group:Parent")
            $Run = Invoke-OZOScript @{ ADGroups = @(@{ Name = "Child"; Path = "DC=x"; Scope = 1; Groups = @("Parent") }) }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 0
            $Run.Sheets["Groups"][0].Messages | Should -Be "Group already exists; skipping"
        }
        It "doesn't nest a group that could not be created" {
            $global:OZOTestState.Failures["New-ADGroup|Child"] = "denied"
            $Run = Invoke-OZOScript @{ ADGroups = @(@{ Name = "Child"; Path = "DC=x"; Scope = 1; Groups = @("Parent") }, @{ Name = "Parent"; Path = "DC=x"; Scope = 1 }) }
            $Run.ExitCode | Should -Be 1
            @($Run.Changes | Where-Object { $_.Command -eq "Add-ADGroupMember" }).Count | Should -Be 0
        }
        It "fails the row, but still adds the other parents, when a parent doesn't exist" {
            $Run = Invoke-OZOScript @{ ADGroups = @(@{ Name = "Child"; Path = "DC=x"; Scope = 1; Groups = @("Nowhere", "Parent") }, @{ Name = "Parent"; Path = "DC=x"; Scope = 1 }) }
            $Run.ExitCode | Should -Be 1
            $Run.Sheets["Groups"][0].Success | Should -BeFalse
            $Run.Sheets["Groups"][0].Messages | Should -BeLike "Adding to parent group Nowhere failed with ?*"
            $Run.Sheets["Groups"][1].Success | Should -BeTrue
            @($Run.Changes | Where-Object { $_.Target -eq "Parent<Child" }).Count | Should -Be 1
        }
    }

    Context "Group Policy objects" {
        It "creates and links a GPO" {
            $Run = Invoke-OZOScript @{ ADGroupPolicyObjects = @(@{ Name = "P"; Links = @("OU=A,DC=x", "OU=B,DC=x") }) }
            $Run.ExitCode | Should -Be 0
            @($Run.Changes | ForEach-Object { $_.Command + " " + $_.Target }) | Should -Be @("New-GPO P", "New-GPLink P>OU=A,DC=x", "New-GPLink P>OU=B,DC=x")
        }
        It "skips an existing GPO without linking it" {
            $null = $global:OZOTestState.Existing.Add("gpo:P")
            $Run = Invoke-OZOScript @{ ADGroupPolicyObjects = @(@{ Name = "P"; Links = @("OU=A,DC=x") }) }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 0
            $Run.Sheets["GPOs"][0].Messages | Should -Be "Group Policy Object already exists; skipping"
        }
        It "creates a GPO whose name starts another GPO's name" {
            $null = $global:OZOTestState.Existing.Add("gpo:Print")
            $Run = Invoke-OZOScript @{ ADGroupPolicyObjects = @(@{ Name = "P" }) }
            @($Run.Changes | ForEach-Object { $_.Command }) | Should -Be @("New-GPO")
        }
        It "fails the row, but still makes the other links, when a link fails" {
            $global:OZOTestState.Failures["New-GPLink|P>OU=A,DC=x"] = "no such OU"
            $Run = Invoke-OZOScript @{ ADGroupPolicyObjects = @(@{ Name = "P"; Links = @("OU=A,DC=x", "OU=B,DC=x") }) }
            $Run.ExitCode | Should -Be 1
            $Run.Sheets["GPOs"][0].Success | Should -BeFalse
            $Run.Sheets["GPOs"][0].Messages | Should -Be "Linking GPO to OU=A,DC=x failed with error no such OU"
            @($Run.Changes | Where-Object { $_.Target -eq "P>OU=B,DC=x" }).Count | Should -Be 1
        }
    }

    Context "Multi-valued entries" {
        # [1.0.1] Each value in a JSON list is its own value. Pinned because OZO's Get-OZOPropertyValue writes an array whole: called as @(Get-OZOPropertyValue ...) in GetList, it turned ["x","y"] into the one value "x y" (@((Get-OZOPropertyValue ...)) unrolls it)
        It "treats Groups <Json> in a user entry as <Label>" -ForEach @(
            @{ Json = '["G1","G2"]'; Label = "two groups"; Expected = @("G1<mmartinez", "G2<mmartinez") }
            @{ Json = '["G1"]'; Label = "one group"; Expected = @("G1<mmartinez") }
            @{ Json = '"G1"'; Label = "one group"; Expected = @("G1<mmartinez") }
            @{ Json = '["G1", "", " ", null]'; Label = "one group, leaving out the empty values"; Expected = @("G1<mmartinez") }
            @{ Json = '[]'; Label = "no groups"; Expected = @() }
            @{ Json = 'null'; Label = "no groups"; Expected = @() }
        ) {
            $null = $global:OZOTestState.Existing.Add("group:G1")
            $null = $global:OZOTestState.Existing.Add("group:G2")
            $Run = Invoke-OZOScript ('{"ADUsers":[{"SamAccountName":"mmartinez","GivenName":"Mae","Surname":"Martinez","Password":"S3cret-Canary!","Path":"OU=People,DC=contoso,DC=com","Groups":' + $Json + '}]}')
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            @($Run.Changes | Where-Object { $_.Command -eq "Add-ADGroupMember" } | ForEach-Object { $_.Target }) | Should -Be $Expected
        }
        It "treats a group's parent Groups [""P1"",""P2""] as two parents" {
            $Run = Invoke-OZOScript '{"ADGroups":[{"Name":"Child","Path":"DC=x","Scope":1,"Groups":["P1","P2"]},{"Name":"P1","Path":"DC=x","Scope":1},{"Name":"P2","Path":"DC=x","Scope":1}]}'
            $Run.ExitCode | Should -Be 0
            @($Run.Changes | Where-Object { $_.Command -eq "Add-ADGroupMember" } | ForEach-Object { $_.Target }) | Should -Be @("P1<Child", "P2<Child")
        }
        It "treats a GPO's Links [""OU=A,DC=x"",""OU=B,DC=x""] as two links" {
            $Run = Invoke-OZOScript '{"ADGroupPolicyObjects":[{"Name":"P","Links":["OU=A,DC=x","OU=B,DC=x"]}]}'
            $Run.ExitCode | Should -Be 0
            @($Run.Changes | Where-Object { $_.Command -eq "New-GPLink" } | ForEach-Object { $_.Target }) | Should -Be @("P>OU=A,DC=x", "P>OU=B,DC=x")
        }
        It "reads a section with one entry, given as an object rather than a list, as one entry" {
            $Run = Invoke-OZOScript '{"ADGroups":{"Name":"Solo","Path":"DC=x","Scope":1}}'
            $Run.ExitCode | Should -Be 0
            @($Run.Changes | ForEach-Object { $_.Command + " " + $_.Target }) | Should -Be @("New-ADGroup Solo")
        }
        It "reads an empty section as no entries" {
            $Run = Invoke-OZOScript '{"ADGroups":[]}'
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 0
            @($Run.Log | ForEach-Object { $_.Message }) | Should -Contain "No objects were processed."
        }
    }

    Context "Users" {
        It "creates a user whose UPN uses the domain's DNS name" {
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser)) }
            $Run.ExitCode | Should -Be 0
            $Run.Changes[0].Parameters.UserPrincipalName | Should -Be "mmartinez@contoso.com"
        }
        It "sets exactly the expected parameters when the entry has only the required keys" {
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser)) }
            @($Run.Changes[0].Parameters.Keys | Where-Object { @("ErrorAction", "Confirm") -notcontains $_ } | Sort-Object) -join "," | Should -Be "DisplayName,Enabled,GivenName,Name,PassThru,PasswordNotRequired,Path,SamAccountName,Server,Surname,UserPrincipalName"
            $Run.Changes[0].Parameters.Name | Should -Be "Mae Martinez"
            $Run.Changes[0].Parameters.DisplayName | Should -Be "Mae Martinez"
            $Run.Changes[0].Parameters.GivenName | Should -Be "Mae"
            $Run.Changes[0].Parameters.Surname | Should -Be "Martinez"
        }
        It "gives the account the password in the file" {
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser)) }
            $Set = @($Run.Changes | Where-Object { $_.Command -eq "Set-ADAccountPassword" })
            $Set.Count | Should -Be 1
            [System.Net.NetworkCredential]::new("", $Set[0].Parameters.NewPassword).Password | Should -BeExactly "S3cret-Canary!"
        }
        It "creates the account disabled, then sets its password, then enables it, and never leaves it able to have no password" {
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser)) }
            @($Run.Changes | ForEach-Object { $_.Command }) | Should -Be @("New-ADUser", "Set-ADAccountPassword", "Set-ADUser")
            $Run.Changes[0].Parameters.Enabled | Should -BeFalse
            # From the start, because an account that doesn't require a password may be given one that breaks the policy
            $Run.Changes[0].Parameters.PasswordNotRequired | Should -BeFalse
            # And at the end, whatever AD made of the first one
            $Run.Changes[2].Parameters.ContainsKey("PasswordNotRequired") | Should -BeTrue
            $Run.Changes[2].Parameters.PasswordNotRequired | Should -BeFalse
            $Users = @($global:OZOTestState.Users.Values)
            $Users.Count | Should -Be 1
            $Users[0].Enabled | Should -BeTrue
            $Users[0].HasPassword | Should -BeTrue
            $Users[0].PasswordNotRequired | Should -BeFalse
        }
        It "leaves no account behind when the password is rejected, so the next run tries again instead of skipping the user" {
            $null = $global:OZOTestState.Existing.Add("group:G1")
            $null = $global:OZOTestState.Rejected.Add("one")
            $Configuration = @{ ADUsers = @((New-OZOTestUser -SamAccountName "one" -Extra @{ Groups = @("G1") }), (New-OZOTestUser -SamAccountName "two")) }
            $Run = Invoke-OZOScript $Configuration
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            $global:OZOTestState.Existing.Contains("user:one") | Should -BeFalse
            @($global:OZOTestState.Users.Values | ForEach-Object { $_.SamAccountName }) | Should -Be @("two")
            $Run.Sheets["Users"][0].Success | Should -BeFalse
            $Run.Sheets["Users"][0].Messages | Should -Be "User creation failed with error The password was rejected with error The password does not meet the requirements; the incomplete account was removed"
            # A user that wasn't created isn't added to its groups, and the next user is still created
            @($Run.Changes | Where-Object { $_.Command -eq "Add-ADGroupMember" }).Count | Should -Be 0
            $Run.Sheets["Users"][1].Success | Should -BeTrue
            # Run again with a password that AD accepts
            $global:OZOTestState.Rejected.Clear()
            $Run = Invoke-OZOScript $Configuration
            $Run.ExitCode | Should -Be 0
            $Run.Sheets["Users"][0].Messages | Should -BeNullOrEmpty
            $Run.Sheets["Users"][1].Messages | Should -Be "User already exists; skipping"
            $global:OZOTestState.Existing.Contains("user:one") | Should -BeTrue
        }
        It "removes the account when it can't be enabled" {
            $global:OZOTestState.Failures["Set-ADUser"] = "denied"
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser)) }
            $Run.ExitCode | Should -Be 1
            $global:OZOTestState.Users.Count | Should -Be 0
            $Run.Sheets["Users"][0].Messages | Should -Be "User creation failed with error Enabling the account failed with error denied; the incomplete account was removed"
        }
        It "says that a disabled account was left when it can't be removed after <Label>" -ForEach @(
            @{ Label = "the password is rejected"; Step = "Set-ADAccountPassword"; Expected = "The password was rejected" }
            @{ Label = "the account can't be enabled"; Step = "Set-ADUser"; Expected = "Enabling the account failed" }
        ) {
            $global:OZOTestState.Failures[$Step] = "denied"
            $global:OZOTestState.Failures["Remove-ADUser"] = "not allowed"
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser)) }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            $Run.Sheets["Users"][0].Success | Should -BeFalse
            $Run.Sheets["Users"][0].Messages | Should -Be ("User creation failed with error " + $Expected + " with error denied; removing the incomplete account failed with error not allowed; the disabled account mmartinez was left and must be deleted by hand")
            @($global:OZOTestState.Users.Values)[0].Enabled | Should -BeFalse
        }
        It "stops, saying so, when New-ADUser returns <_> GUID" -ForEach @("none", "empty") {
            $global:OZOTestState.Guids = $_
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser)) }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            @($Run.Changes | ForEach-Object { $_.Command }) | Should -Be @("New-ADUser")
            $Run.Sheets["Users"][0].Messages | Should -Be "User creation failed with error AD didn't return the new account's GUID; a disabled account mmartinez may have been left and must be checked by hand"
        }
        It "removes nothing when the account itself can't be created, because it may be somebody else's" {
            $global:OZOTestState.Failures["New-ADUser"] = "The specified account already exists"
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser)) }
            $Run.ExitCode | Should -Be 1
            @($Run.Changes | ForEach-Object { $_.Command }) | Should -Be @("New-ADUser")
            $Run.Sheets["Users"][0].Messages | Should -Be "User creation failed with error The specified account already exists"
        }
        It "sets Title, Division and EmployeeID, the last as a string, when the entry has them" {
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser -Extra @{ Title = "IT Director"; Division = "IT"; EmployeeID = 439938 })) }
            $Run.Changes[0].Parameters.Title | Should -Be "IT Director"
            $Run.Changes[0].Parameters.Division | Should -Be "IT"
            $Run.Changes[0].Parameters.EmployeeID | Should -BeExactly "439938"
        }
        It "adds the user to its groups" {
            $null = $global:OZOTestState.Existing.Add("group:G1")
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser -Extra @{ Groups = @("G1") })) }
            $Run.ExitCode | Should -Be 0
            @($Run.Changes | ForEach-Object { $_.Command + " " + $_.Target }) | Should -Be @("New-ADUser mmartinez", "Set-ADAccountPassword mmartinez", "Set-ADUser mmartinez", "Add-ADGroupMember G1<mmartinez")
        }
        It "fails the row, but still adds the other groups, when a group add fails" {
            $null = $global:OZOTestState.Existing.Add("group:G1")
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser -Extra @{ Groups = @("Nowhere", "G1") })) }
            $Run.ExitCode | Should -Be 1
            $Run.Sheets["Users"][0].Success | Should -BeFalse
            $Run.Sheets["Users"][0].Messages | Should -BeLike "Adding user to the Nowhere group failed with error ?*"
            @($Run.Changes | Where-Object { $_.Target -eq "G1<mmartinez" }).Count | Should -Be 1
        }
        It "skips an existing user, whatever its groups and the directive say" {
            $null = $global:OZOTestState.Existing.Add("user:mmartinez")
            $null = $global:OZOTestState.Existing.Add("group:G1")
            $Run = Invoke-OZOScript @{ ADUserDefaults = @{ PasswordNeverExpires = $true }; ADUsers = @((New-OZOTestUser -Extra @{ Groups = @("G1"); PasswordNeverExpires = $true })) }
            $Run.ExitCode | Should -Be 0
            $Run.Changes.Count | Should -Be 0
            $Run.Sheets["Users"][0].Messages | Should -Be "User already exists; skipping"
        }
    }

    Context "Password expiry" {
        It "sets <Expected> when the default is <Default> and the user's own value is <Own>" -ForEach @(
            @{ Default = $null; Own = $null; Expected = "nothing" }
            @{ Default = $true; Own = $null; Expected = "True" }
            @{ Default = $false; Own = $null; Expected = "False" }
            @{ Default = $true; Own = $false; Expected = "False" }
            @{ Default = $false; Own = $true; Expected = "True" }
            @{ Default = $null; Own = $true; Expected = "True" }
            @{ Default = $null; Own = $false; Expected = "False" }
        ) {
            $Configuration = @{ ADUsers = @((New-OZOTestUser)) }
            If ($null -ne $Default) { $Configuration.ADUserDefaults = @{ PasswordNeverExpires = $Default } }
            If ($null -ne $Own) { $Configuration.ADUsers[0].PasswordNeverExpires = $Own }
            $Run = Invoke-OZOScript $Configuration
            $Run.ExitCode | Should -Be 0
            $Run.Changes[0].Command | Should -Be "New-ADUser"
            If ($Expected -eq "nothing") {
                $Run.Changes[0].Parameters.ContainsKey("PasswordNeverExpires") | Should -BeFalse
            } Else {
                [String]$Run.Changes[0].Parameters["PasswordNeverExpires"] | Should -Be $Expected
            }
        }
        It "gives one user's own value to that user only" {
            $Run = Invoke-OZOScript @{ ADUsers = @((New-OZOTestUser -SamAccountName "one" -Extra @{ PasswordNeverExpires = $true }), (New-OZOTestUser -SamAccountName "two")) }
            $Created = @($Run.Changes | Where-Object { $_.Command -eq "New-ADUser" })
            $Created[0].Parameters["PasswordNeverExpires"] | Should -BeTrue
            $Created[1].Parameters.ContainsKey("PasswordNeverExpires") | Should -BeFalse
        }
        It "accepts an empty ADUserDefaults" {
            $Run = Invoke-OZOScript @{ ADUserDefaults = @{}; ADUsers = @((New-OZOTestUser)) }
            $Run.ExitCode | Should -Be 0
            $Run.Changes[0].Parameters.ContainsKey("PasswordNeverExpires") | Should -BeFalse
        }
        It "rejects <Label>, naming the place, and changes nothing" -ForEach @(
            @{ Label = "the string true as a default"; Json = '{"ADUserDefaults":{"PasswordNeverExpires":"true"},"ADOrganizationalUnits":[{"Name":"A","Path":"DC=x"}]}'; Place = "ADUserDefaults" }
            @{ Label = "the number 1 as a default"; Json = '{"ADUserDefaults":{"PasswordNeverExpires":1},"ADOrganizationalUnits":[{"Name":"A","Path":"DC=x"}]}'; Place = "ADUserDefaults" }
            @{ Label = "null as a default"; Json = '{"ADUserDefaults":{"PasswordNeverExpires":null},"ADOrganizationalUnits":[{"Name":"A","Path":"DC=x"}]}'; Place = "ADUserDefaults" }
            @{ Label = "the string true for a user"; Json = '{"ADOrganizationalUnits":[{"Name":"A","Path":"DC=x"}],"ADUsers":[{"SamAccountName":"mae","PasswordNeverExpires":"true"}]}'; Place = "user mae" }
            @{ Label = "the number 1 for a user"; Json = '{"ADOrganizationalUnits":[{"Name":"A","Path":"DC=x"}],"ADUsers":[{"SamAccountName":"ok","PasswordNeverExpires":true},{"SamAccountName":"mae","PasswordNeverExpires":1}]}'; Place = "user mae" }
            @{ Label = "an ADUserDefaults that isn't an object"; Json = '{"ADUserDefaults":true,"ADOrganizationalUnits":[{"Name":"A","Path":"DC=x"}]}'; Place = "ADUserDefaults" }
        ) {
            $Run = Invoke-OZOScript $Json
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            $Run.Changes.Count | Should -Be 0
            $Run.Files.Count | Should -Be 0
            $Errors = @($Run.Log | Where-Object { $_.Level -eq "Error" })
            $Errors.Count | Should -Be 1
            $Errors[0].Message | Should -Match ([Regex]::Escape($Place))
        }
    }

    Context "Errors in one row" {
        It "doesn't create <Label> when the lookup fails for a reason other than not found" -ForEach @(
            @{ Label = "an OU"; Sheet = "OUs"; Key = "ADOrganizationalUnits"; Entry = @{ Name = "A"; Path = "DC=x" }; Lookup = "Get-ADOrganizationalUnit"; Type = "Organizational Unit" }
            @{ Label = "a computer"; Sheet = "Computers"; Key = "ADComputers"; Entry = @{ ComputerName = "A"; Path = "DC=x" }; Lookup = "Get-ADComputer"; Type = "Computer" }
            @{ Label = "a contact"; Sheet = "Contacts"; Key = "ADContacts"; Entry = @{ FirstName = "A"; LastName = "B"; Path = "DC=x" }; Lookup = "Get-ADObject"; Type = "Contact" }
            @{ Label = "a group"; Sheet = "Groups"; Key = "ADGroups"; Entry = @{ Name = "A"; Path = "DC=x"; Scope = 1 }; Lookup = "Get-ADGroup"; Type = "Group" }
            @{ Label = "a GPO"; Sheet = "GPOs"; Key = "ADGroupPolicyObjects"; Entry = @{ Name = "A"; Links = @() }; Lookup = "Get-GPO"; Type = "Group Policy Object" }
            @{ Label = "a user"; Sheet = "Users"; Key = "ADUsers"; Entry = @{ SamAccountName = "A"; GivenName = "A"; Surname = "B"; Password = "p"; Path = "DC=x" }; Lookup = "Get-ADUser"; Type = "User" }
        ) {
            $global:OZOTestState.Failures[$Lookup] = "Unable to contact the server"
            $Run = Invoke-OZOScript @{ $Key = @($Entry) }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            $Run.Changes.Count | Should -Be 0
            $Run.Sheets[$Sheet][0].Success | Should -BeFalse
            $Run.Sheets[$Sheet][0].Messages | Should -Be ($Type + " lookup failed with error Unable to contact the server")
        }
        It "reports a failed <Command>, manages the next entry and writes the report" -ForEach @(
            @{ Command = "New-ADOrganizationalUnit"; Sheet = "OUs"; Key = "ADOrganizationalUnits"; First = @{ Name = "A"; Path = "DC=x" }; Second = @{ Name = "B"; Path = "DC=x" }; Type = "Organizational Unit" }
            @{ Command = "New-ADComputer"; Sheet = "Computers"; Key = "ADComputers"; First = @{ ComputerName = "A"; Path = "DC=x" }; Second = @{ ComputerName = "B"; Path = "DC=x" }; Type = "Computer" }
            @{ Command = "New-ADObject"; Sheet = "Contacts"; Key = "ADContacts"; First = @{ LastName = "A"; Path = "DC=x" }; Second = @{ LastName = "B"; Path = "DC=x" }; Type = "Contact" }
            @{ Command = "New-ADGroup"; Sheet = "Groups"; Key = "ADGroups"; First = @{ Name = "A"; Path = "DC=x"; Scope = 1 }; Second = @{ Name = "B"; Path = "DC=x"; Scope = 1 }; Type = "Group" }
            @{ Command = "New-GPO"; Sheet = "GPOs"; Key = "ADGroupPolicyObjects"; First = @{ Name = "A"; Links = @("OU=x") }; Second = @{ Name = "B" }; Type = "Group Policy Object" }
            @{ Command = "New-ADUser"; Sheet = "Users"; Key = "ADUsers"; First = @{ SamAccountName = "A"; Surname = "B"; Password = "p"; Path = "DC=x"; Groups = @("G") }; Second = @{ SamAccountName = "B"; Surname = "C"; Password = "p"; Path = "DC=x" }; Type = "User" }
        ) {
            $global:OZOTestState.Failures[$Command + "|A"] = "denied"
            $Run = Invoke-OZOScript @{ $Key = @($First, $Second) }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            $Run.Sheets[$Sheet][0].Success | Should -BeFalse
            $Run.Sheets[$Sheet][0].Messages | Should -Be ($Type + " creation failed with error denied")
            $Run.Sheets[$Sheet][1].Success | Should -BeTrue
            @($Run.Changes | ForEach-Object { $_.Target } | Select-Object -Unique) | Should -Be @("A", "B")
            $Run.Files.Count | Should -Be 1
        }
        It "fails only the row of <Label>, and names the key" -ForEach @(
            @{ Label = "an OU with no Name"; Sheet = "OUs"; Key = "ADOrganizationalUnits"; Entry = @{ Path = "DC=x" }; Missing = "Name" }
            @{ Label = "an OU with no Path"; Sheet = "OUs"; Key = "ADOrganizationalUnits"; Entry = @{ Name = "A" }; Missing = "Path" }
            @{ Label = "a computer with no ComputerName"; Sheet = "Computers"; Key = "ADComputers"; Entry = @{ Name = "A"; Path = "DC=x" }; Missing = "ComputerName" }
            @{ Label = "a contact with no Path"; Sheet = "Contacts"; Key = "ADContacts"; Entry = @{ LastName = "A" }; Missing = "Path" }
            @{ Label = "a contact with no name"; Sheet = "Contacts"; Key = "ADContacts"; Entry = @{ Path = "DC=x" }; Missing = "FirstName or LastName" }
            @{ Label = "a group with no Scope"; Sheet = "Groups"; Key = "ADGroups"; Entry = @{ Name = "A"; Path = "DC=x" }; Missing = "Scope" }
            @{ Label = "a GPO with no Name"; Sheet = "GPOs"; Key = "ADGroupPolicyObjects"; Entry = @{ Links = @("OU=x") }; Missing = "Name" }
            @{ Label = "a user with no Password"; Sheet = "Users"; Key = "ADUsers"; Entry = @{ SamAccountName = "A"; Surname = "B"; Path = "DC=x" }; Missing = "Password" }
            @{ Label = "a user with no SamAccountName"; Sheet = "Users"; Key = "ADUsers"; Entry = @{ Password = "A"; Surname = "B"; Path = "DC=x" }; Missing = "SamAccountName" }
            @{ Label = "a user with no name"; Sheet = "Users"; Key = "ADUsers"; Entry = @{ SamAccountName = "A"; Password = "p"; Path = "DC=x" }; Missing = "GivenName or Surname" }
        ) {
            $Run = Invoke-OZOScript @{ $Key = @($Entry) }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            $Run.Changes.Count | Should -Be 0
            $Run.Sheets[$Sheet].Count | Should -Be 1
            $Run.Sheets[$Sheet][0].Success | Should -BeFalse
            $Run.Sheets[$Sheet][0].Messages | Should -Be ("The configuration entry has no " + $Missing)
        }
        It "accepts entries without the optional Groups and Links keys" {
            $Run = Invoke-OZOScript @{ ADGroups = @(@{ Name = "G"; Path = "DC=x"; Scope = 1 }); ADGroupPolicyObjects = @(@{ Name = "P" }); ADUsers = @((New-OZOTestUser)) }
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 0
            @($Run.Changes | ForEach-Object { $_.Command }) | Should -Be @("New-ADGroup", "New-GPO", "New-ADUser", "Set-ADAccountPassword", "Set-ADUser")
        }
        It "survives a null entry and an entry that is text" {
            $Run = Invoke-OZOScript '{"ADGroups":[null,"text",{"Name":"G","Path":"DC=x","Scope":1}]}'
            $Run.Crash | Should -BeNullOrEmpty
            $Run.ExitCode | Should -Be 1
            @($Run.Sheets["Groups"] | ForEach-Object { $_.Success }) | Should -Be @($false, $false, $true)
        }
    }
}
