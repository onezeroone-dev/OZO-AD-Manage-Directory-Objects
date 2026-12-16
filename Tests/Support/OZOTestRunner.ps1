<#
    .SYNOPSIS
    Helpers for Invoke-UnitTests.ps1, kept apart so that the unit tests can check them.
#>

# FUNCTIONS
# Get-OZOTestDisplayName function
Function Get-OZOTestDisplayName {
    <#
        .SYNOPSIS
        Returns the full name of a Pester test, with each <Key> in it replaced by the test's data, and control characters shown as escapes.
        .DESCRIPTION
        Pester expands the <Key> templates of a data-driven test just before its body runs, so a test that BeforeEach skips keeps them in ExpandedPath. The Get-OZOTestDisplayName function expands them from the test's Data: <Key> from a hashtable, and <_> from any other value. A template without a matching key is left as it is. Tab, carriage return and line feed are shown as `t, `r and `n, and other control characters as [char]0xNN, so a warning stays on one readable line.
        .PARAMETER Test
        Specifies a test from the Passed, Failed or Skipped list of the result of Invoke-Pester -PassThru, or any object with ExpandedPath and Data properties.
        .EXAMPLE
        Get-OZOTestDisplayName -Test $Result.Skipped[0]
        Returns the name of the first skipped test, with its templates expanded.
        .INPUTS
        None.
        .OUTPUTS
        System.String
    #>

    # Parameters
    [CmdletBinding()]
    [OutputType([String])]
    Param ([Parameter(Mandatory = $true)][ValidateNotNull()][Object]$Test)
    # Get the test's data
    $Data = $Test.Data
    # Replace each <Key> template in the test's path with its value
    $Name = [Regex]::Replace([String]$Test.ExpandedPath, '<([^<>]+)>', {
            Param ($Match)
            # Get the template's key
            $Key = $Match.Groups[1].Value
            # Determine if the data is a hashtable with the key
            If ($Data -is [System.Collections.IDictionary] -and $Data.Contains($Key)) {
                # Data is a hashtable with the key; return its value
                return [String]$Data[$Key]
            }
            # ElseIf determine if the template is <_> and the data is a single value
            ElseIf ($Key -eq "_" -and $null -ne $Data -and $Data -isnot [System.Collections.IDictionary]) {
                # Data is a single value; return it
                return [String]$Data
            }
            # Data has no value for the template; return the template unchanged
            return $Match.Value
        })
    # Return the name with each control character shown as an escape
    return [Regex]::Replace($Name, '[\x00-\x1F\x7F]', {
            Param ($Match)
            # Switch on the character code to choose its escape
            Switch ([Int][Char]$Match.Value) {
                # 9 is a tab; return `t
                9 { return '`t' }
                # 10 is a line feed; return `n
                10 { return '`n' }
                # 13 is a carriage return; return `r
                13 { return '`r' }
                # Any other code is another control character; return it as [char]0xNN
                Default { return ('[char]0x{0:X2}' -f [Int][Char]$Match.Value) }
            }
        })
}
