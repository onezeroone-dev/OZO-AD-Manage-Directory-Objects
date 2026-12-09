# PSScriptAnalyzer settings for this repository; keep this file in every script made from the template
# Run from the repository root:
#   Invoke-ScriptAnalyzer -Path . -Recurse -Settings .\PSScriptAnalyzerSettings.psd1
# Information-level findings (such as trailing whitespace) are checked separately with -Severity Information.
@{
    # Report errors and warnings
    Severity = @('Error', 'Warning')
}
