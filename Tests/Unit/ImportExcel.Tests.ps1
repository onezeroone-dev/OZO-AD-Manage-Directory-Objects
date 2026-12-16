# Writes cells through the real ConvertTo-OZOExcelLiteral (from the development copy of OZOStrings) and the real Export-Excel, then reads the
# workbook back, to pin how ImportExcel writes a StringBuilder (PaulBlart asked for this test, function consolidation, 2026-12). The other
# tests use a fake Export-Excel that copies ImportExcel 7.8.10's rules; this one checks those rules against the installed ImportExcel. It
# is skipped when ImportExcel isn't installed. It uses no fake modules and reaches no domain; the workbook is written under the TestDrive.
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
