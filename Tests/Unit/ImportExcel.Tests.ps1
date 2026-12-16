<#
    .SYNOPSIS
    Checks ConvertTo-OZOExcelLiteral, and the fake Export-Excel's cell rules, against the real ImportExcel module.
    .DESCRIPTION
    Writes cells through the real ConvertTo-OZOExcelLiteral, from the development copy of OZOStrings, and the real Export-Excel, then reads the workbook back, to pin how ImportExcel writes a StringBuilder. The other tests use a fake Export-Excel that copies the rules of ImportExcel 7.8.10; this file checks those rules against the installed ImportExcel by calling the fake's ConvertTo-OZOTestCell directly. The tests that need ImportExcel are skipped when it isn't installed. The file uses no fake modules and reaches no domain; the workbooks are written under the TestDrive.
    .NOTES
    PaulBlart asked for this test during the function consolidation in December 2026.
#>
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Pester shares variables between BeforeAll and It.')]
Param ()

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestSupport.ps1")
    $script:ImportExcel = @(Get-Module -ListAvailable -Name ImportExcel | Sort-Object -Property Version -Descending)
    If ($script:ImportExcel.Count -gt 0) {
        Import-Module -Name $script:ImportExcel[0].Path -Force -ErrorAction Stop
        Import-Module -Name (Get-OZODevModulePath -Name OZOStrings) -Force -ErrorAction Stop
    }
    # Export-OZOTestWorkbook function; writes one row through the guard, as the script does (with NoGuard, without the guard and without NoHyperLinkConversion), and returns the worksheet's cells in row 2, keyed by column name
    Function Export-OZOTestWorkbook ([Hashtable]$Values, [Switch]$NoGuard) {
        $Path = Join-Path -Path $TestDrive -ChildPath ([Guid]::NewGuid().ToString("N") + ".xlsx")
        $Row = [PSCustomObject]$Values
        If ($NoGuard -eq $false) {
            ForEach ($Property in $Row.PSObject.Properties) { $Property.Value = (OZOStrings\ConvertTo-OZOExcelLiteral -Value $Property.Value) }
        }
        $Parameters = @{ Path = $Path; WorksheetName = "Report" }
        If ($NoGuard -eq $false -and (Get-Command -Name "Export-Excel").Parameters.ContainsKey("NoHyperLinkConversion")) { $Parameters["NoHyperLinkConversion"] = "*" }
        $Row | Export-Excel @Parameters -ErrorAction Stop
        $Package = Open-ExcelPackage -Path $Path
        Try {
            $Sheet = $Package.Workbook.Worksheets["Report"]
            $Cells = @{}
            For ($Column = 1; $Column -le $Values.Count; $Column++) {
                $Cell = $Sheet.Cells[2, $Column]
                $Cells[[String]$Sheet.Cells[1, $Column].Value] = [PSCustomObject]@{ Value = $Cell.Value; Text = $Cell.Text; Formula = $Cell.Formula; Hyperlink = $Cell.Hyperlink }
            }
            return $Cells
        } Finally {
            Close-ExcelPackage -ExcelPackage $Package -NoSave
        }
    }
}

AfterAll {
    Remove-Module -Name OZOStrings, ImportExcel -Force -ErrorAction SilentlyContinue
}

Describe "The real Export-Excel, with ConvertTo-OZOExcelLiteral (CWE-1236)" {
    BeforeEach {
        If ($script:ImportExcel.Count -eq 0) { Set-ItResult -Skipped -Because "ImportExcel isn't installed" }
    }
    It "writes <Text> as plain text, with no formula and no hyperlink" -ForEach @(
        @{ Text = "=1+1" }
        @{ Text = "@SUM(A1)" }
        @{ Text = "+1+1" }
        @{ Text = "-5" }
        @{ Text = "`t5" }
        @{ Text = "`r5" }
        @{ Text = "https://example.invalid/" }
    ) {
        $Cells = Export-OZOTestWorkbook -Values @{ Messages = $Text }
        $Cells["Messages"].Formula | Should -BeNullOrEmpty
        $Cells["Messages"].Hyperlink | Should -BeNullOrEmpty
        $Cells["Messages"].Value | Should -BeOfType [String]
        # The workbook's XML reads a carriage return back as a line feed, so compare with that; the cell is still text
        $Cells["Messages"].Value | Should -BeExactly ($Text -replace "`r", "`n")
    }
    # ImportExcel 7.8.10 writes +1+1 and @SUM(A1) as plain text even without the guard, so their rows above can't fail (the last Describe pins this); the next two tests show that the other rows can
    It "writes <Label> as the number <Number> without the guards, so its row in the test above can fail" -ForEach @(
        @{ Label = "-5"; Text = "-5"; Number = -5 }
        @{ Label = "tab+5"; Text = "`t5"; Number = 5 }
        @{ Label = "CR+5"; Text = "`r5"; Number = 5 }
    ) {
        $Cells = Export-OZOTestWorkbook -Values @{ Messages = $Text } -NoGuard
        $Cells["Messages"].Value | Should -BeOfType [Double]
        $Cells["Messages"].Value | Should -Be $Number
    }
    It "writes a formula and a hyperlink without the guards, so the test above can fail" {
        $Cells = Export-OZOTestWorkbook -Values @{ Messages = "=1+1"; Web = "https://example.invalid/" } -NoGuard
        $Cells["Messages"].Formula | Should -Not -BeNullOrEmpty
        $Cells["Web"].Hyperlink | Should -Not -BeNullOrEmpty
    }
    It "keeps the Success column's Boolean and ordinary text as they were, through the guard" {
        $Cells = Export-OZOTestWorkbook -Values @{ Success = $true; Messages = "Granted" }
        $Cells["Success"].Value | Should -BeOfType [Boolean]
        $Cells["Success"].Value | Should -Be $true
        $Cells["Messages"].Value | Should -BeExactly "Granted"
    }
}

Describe "The fake Export-Excel's cell rules (ConvertTo-OZOTestCell in OZOTestFakes.psm1)" {
    BeforeAll {
        # Define ConvertTo-OZOTestCell here, taken unchanged from OZOTestFakes.psm1, which is meant to load only in the tests' child processes
        $Path = Join-Path -Path $PSScriptRoot -ChildPath "..\Support\OZOTestFakes.psm1"
        $Found = @([System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null).FindAll({ Param ($Node) $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq "ConvertTo-OZOTestCell" }, $false))
        $Found.Count | Should -Be 1
        . ([ScriptBlock]::Create($Found[0].Extent.Text))
        # Get-OZOFakeCellKind function; describes what the fake returned, as Kind (Formula, Hyperlink or the value's type) and Value
        Function Get-OZOFakeCellKind ($Cell) {
            If ($null -ne $Cell -and $null -ne $Cell.PSObject.Properties["Formula"]) { return [PSCustomObject]@{ Kind = "Formula"; Value = [String]$Cell.Formula } }
            If ($null -ne $Cell -and $null -ne $Cell.PSObject.Properties["Hyperlink"]) { return [PSCustomObject]@{ Kind = "Hyperlink"; Value = [String]$Cell.Hyperlink } }
            return [PSCustomObject]@{ Kind = $Cell.GetType().Name; Value = $Cell }
        }
        # Get-OZORealCellKind function; writes the value unguarded through the real Export-Excel, with NoHyperLinkConversion if given, and describes the cell as Get-OZOFakeCellKind does
        Function Get-OZORealCellKind ($Value, [String[]]$NoHyperLinkConversion) {
            $Path = Join-Path -Path $TestDrive -ChildPath ([Guid]::NewGuid().ToString("N") + ".xlsx")
            $Parameters = @{ Path = $Path; WorksheetName = "Report" }
            If (@($NoHyperLinkConversion).Count -gt 0) { $Parameters["NoHyperLinkConversion"] = $NoHyperLinkConversion }
            [PSCustomObject]@{ Cell = $Value } | Export-Excel @Parameters -ErrorAction Stop
            $Package = Open-ExcelPackage -Path $Path
            Try {
                $Cell = $Package.Workbook.Worksheets["Report"].Cells[2, 1]
                If ([String]::IsNullOrEmpty($Cell.Formula) -eq $false) { return [PSCustomObject]@{ Kind = "Formula"; Value = [String]$Cell.Formula } }
                If ($null -ne $Cell.Hyperlink) { return [PSCustomObject]@{ Kind = "Hyperlink"; Value = [String]$Cell.Hyperlink } }
                return [PSCustomObject]@{ Kind = $Cell.Value.GetType().Name; Value = $Cell.Value }
            } Finally {
                Close-ExcelPackage -ExcelPackage $Package -NoSave
            }
        }
    }
    BeforeDiscovery {
        # The cases: the value, NoHyperLinkConversion, and what ImportExcel 7.8.10 writes
        $script:FakeCellCases = @(
            @{ Label = "=1+1"; Value = "=1+1"; NoHyperLinkConversion = @(); Kind = "Formula"; Expected = "1+1" }
            @{ Label = "a URL"; Value = "https://example.invalid/"; NoHyperLinkConversion = @(); Kind = "Hyperlink"; Expected = "https://example.invalid/" }
            @{ Label = "a URL with -NoHyperLinkConversion *"; Value = "https://example.invalid/"; NoHyperLinkConversion = @("*"); Kind = "String"; Expected = "https://example.invalid/" }
            @{ Label = "-5"; Value = "-5"; NoHyperLinkConversion = @(); Kind = "Double"; Expected = -5 }
            @{ Label = "tab+5"; Value = "`t5"; NoHyperLinkConversion = @(); Kind = "Double"; Expected = 5 }
            @{ Label = "+1+1"; Value = "+1+1"; NoHyperLinkConversion = @(); Kind = "String"; Expected = "+1+1" }
            @{ Label = "@SUM(A1)"; Value = "@SUM(A1)"; NoHyperLinkConversion = @(); Kind = "String"; Expected = "@SUM(A1)" }
            @{ Label = "abc"; Value = "abc"; NoHyperLinkConversion = @(); Kind = "String"; Expected = "abc" }
            @{ Label = "a StringBuilder holding =1+1"; Value = [System.Text.StringBuilder]::new("=1+1"); NoHyperLinkConversion = @(); Kind = "String"; Expected = "=1+1" }
            @{ Label = "the Boolean True"; Value = $true; NoHyperLinkConversion = @(); Kind = "Boolean"; Expected = $true }
        )
    }
    It "turns <Label> into a <Kind> cell" -ForEach $script:FakeCellCases {
        $Cell = Get-OZOFakeCellKind (ConvertTo-OZOTestCell -Value $Value -NoHyperLinkConversion $NoHyperLinkConversion)
        $Cell.Kind | Should -BeExactly $Kind
        $Cell.Value | Should -Be $Expected
    }
    It "turns <Label> into the same cell as the real Export-Excel" -ForEach $script:FakeCellCases {
        If ($script:ImportExcel.Count -eq 0) { Set-ItResult -Skipped -Because "ImportExcel isn't installed" }
        $Real = Get-OZORealCellKind -Value $Value -NoHyperLinkConversion $NoHyperLinkConversion
        $Fake = Get-OZOFakeCellKind (ConvertTo-OZOTestCell -Value $Value -NoHyperLinkConversion $NoHyperLinkConversion)
        $Fake.Kind | Should -BeExactly $Real.Kind
        $Fake.Value | Should -Be $Real.Value
    }
}
