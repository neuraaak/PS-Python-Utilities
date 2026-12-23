<#
    PSScriptAnalyzer configuration for PS-Python-Utilities.

    Detected automatically by the VS Code PowerShell extension: it is the
    default value of `powershell.scriptAnalysis.settingsPath`, provided THIS
    folder is opened as the workspace root. Otherwise, point to it explicitly:

        "powershell.scriptAnalysis.settingsPath": "PS-Python-Utilities/PSScriptAnalyzerSettings.psd1"

    The same file drives formatting: PSPlaceOpenBrace and related rules are the
    ones applied by `Invoke-Formatter` AND by the extension's formatter, so
    manual formatting cannot drift from what the lint checks.

    Chosen style: Stroustrup (opening brace at end of line, `else` and `catch`
    on their own line), 4 spaces. Same rules as PS5-Core and PS7-Core.
#>

@{
    # The default rules, minus the exclusions below.
    IncludeDefaultRules = $true

    ExcludeRules        = @(
        # The module never writes to the console. Write-Host only appears in
        # scripts/, whose job it is: displaying a check report.
        'PSAvoidUsingWriteHost',

        # New-PythonVirtualEnvironment and Update-PythonVirtualEnvironment do
        # not expose -WhatIf: their contract is to return a structured result,
        # and the caller decides before calling (Test-*Status and
        # Get-Python*Command plan without running anything).
        'PSUseShouldProcessForStateChangingFunctions',

        # Information severity, and it fires on functions whose return type is
        # already documented in the help.
        'PSUseOutputTypeCorrectly',

        # Get-DefaultExcludedFolders returns a list, and the plural says so.
        # Renaming it would break callers without clarifying anything.
        'PSUseSingularNouns'
    )

    # Deliberately LEFT ENABLED:
    #   PSAvoidUsingEmptyCatchBlock       catches real oversights.
    #   PSReviewUnusedParameter           finds dead parameters.

    Rules               = @{

        # --- Formatting: braces ---------------------------------------
        # OnSameLine + NewLineAfter on the closing brace = Stroustrup. With
        # OTBS, `else` would move up next to the closing brace, which this
        # repository does not do.
        PSPlaceOpenBrace           = @{
            Enable             = $true
            OnSameLine         = $true
            NewLineAfter       = $true
            IgnoreOneLineBlock = $true
        }

        PSPlaceCloseBrace          = @{
            Enable             = $true
            NewLineAfter       = $true
            IgnoreOneLineBlock = $true
            NoEmptyLineBefore  = $false
        }

        # --- Formatting: indentation and whitespace --------------------
        PSUseConsistentIndentation = @{
            Enable              = $true
            Kind                = 'space'
            IndentationSize     = 4
            PipelineIndentation = 'IncreaseIndentationForFirstPipeline'
        }

        PSUseConsistentWhitespace  = @{
            Enable          = $true
            CheckInnerBrace = $true
            CheckOpenBrace  = $true
            CheckOpenParen  = $true
            CheckPipe       = $true
            CheckSeparator  = $true

            # $false, and this is NOT an oversight: CheckOperator requires a
            # single space around `=`, which undoes the alignment that
            # PSAlignAssignmentStatement sets just below. The two rules
            # contradict each other; this repository aligns, so this one yields.
            CheckOperator   = $false
        }

        # Hashtables in this repository are aligned on `=`: the rule maintains
        # that alignment instead of undoing it on every format.
        PSAlignAssignmentStatement = @{
            Enable         = $true
            CheckHashtable = $true
        }

        # Disabled: the rule asks to rewrite the `-eq` operator as `EQ`, which
        # is not a casing fix but a known defect of its implementation.
        PSUseCorrectCasing         = @{
            Enable = $false
        }
    }
}
