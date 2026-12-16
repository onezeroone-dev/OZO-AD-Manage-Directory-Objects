<#
    .SYNOPSIS
    Helpers for Invoke-UnitTests.ps1, kept apart so that the unit tests can check them.
#>

# Get-OZOTestDisplayName function
Function Get-OZOTestDisplayName {
    <#
        .SYNOPSIS
        Returns the full name of a Pester test, with each <Key> in it replaced by the test's data, and control characters shown as escapes.
        .DESCRIPTION
        Pester expands the <Key> templates of a data-driven test just before its body runs, so a test that BeforeEach skips keeps them in ExpandedPath. This expands them from the test's Data: <Key> from a hashtable, <_> from any other value. A template without a matching key is left as it is. Tab, carriage return and line feed are shown as `t, `r and `n, and other control characters as [char]0xNN, so a warning stays on one readable line.
        .PARAMETER Test
        Specifies a test from the Passed, Failed or Skipped list of the result of Invoke-Pester -PassThru, or any object with ExpandedPath and Data properties.
        .EXAMPLE
        Get-OZOTestDisplayName -Test $Result.Skipped[0]
        Returns the name of the first skipped test, with its templates expanded.
    #>

    # Parameters
    [CmdletBinding()]
    [OutputType([String])]
    Param ([Parameter(Mandatory = $true)][ValidateNotNull()][Object]$Test)
    $Data = $Test.Data
    $Name = [Regex]::Replace([String]$Test.ExpandedPath, '<([^<>]+)>', {
            Param ($Match)
            $Key = $Match.Groups[1].Value
            # Determine if the data has a value for the template
            If ($Data -is [System.Collections.IDictionary] -and $Data.Contains($Key)) {
                # A hashtable with the key; use its value
                return [String]$Data[$Key]
            } ElseIf ($Key -eq "_" -and $null -ne $Data -and $Data -isnot [System.Collections.IDictionary]) {
                # A single value; use it
                return [String]$Data
            }
            # No value; keep the template
            return $Match.Value
        })
    # Show control characters as escapes
    return [Regex]::Replace($Name, '[\x00-\x1F\x7F]', {
            Param ($Match)
            Switch ([Int][Char]$Match.Value) {
                9 { return '`t' }
                10 { return '`n' }
                13 { return '`r' }
                Default { return ('[char]0x{0:X2}' -f [Int][Char]$Match.Value) }
            }
        })
}
