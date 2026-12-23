<#
    Configuration PSScriptAnalyzer de PS-Python-Utilities.

    Detectee automatiquement par l'extension PowerShell de VS Code : c'est la
    valeur par defaut de `powershell.scriptAnalysis.settingsPath`, a condition
    d'ouvrir CE dossier comme racine du workspace. Sinon, pointer explicitement :

        "powershell.scriptAnalysis.settingsPath": "PS-Python-Utilities/PSScriptAnalyzerSettings.psd1"

    Le meme fichier sert au formatage : les regles PSPlaceOpenBrace & consorts
    sont celles qu'appliquent `Invoke-Formatter` ET le formateur de l'extension,
    ce qui evite qu'un formatage a la main diverge de ce que verifie le lint.

    Style retenu : Stroustrup (accolade ouvrante en fin de ligne, `else` et
    `catch` sur leur propre ligne), 4 espaces. Memes regles que PS5-Core et
    PS7-Core.
#>

@{
    # Les regles par defaut, moins les exclusions ci-dessous.
    IncludeDefaultRules = $true

    ExcludeRules        = @(
        # Le module ne fait aucune sortie console. Write-Host n'apparait que
        # dans scripts/, dont c'est le role : afficher un rapport de controle.
        'PSAvoidUsingWriteHost',

        # New-PythonVirtualEnvironment et Update-PythonVirtualEnvironment
        # n'exposent pas -WhatIf : leur contrat est de renvoyer un resultat
        # structure, et l'appelant decide avant d'appeler (Test-*Status,
        # Get-Python*Command planifient sans rien executer).
        'PSUseShouldProcessForStateChangingFunctions',

        # Severity Information, et se declenche sur des fonctions dont le type
        # de retour est deja documente dans l'aide.
        'PSUseOutputTypeCorrectly',

        # Get-DefaultExcludedFolders renvoie une liste, et le pluriel le dit.
        # La renommer casserait les appelants sans rien clarifier.
        'PSUseSingularNouns'
    )

    # Volontairement LAISSEES ACTIVES :
    #   PSAvoidUsingEmptyCatchBlock       attrape les vrais oublis.
    #   PSReviewUnusedParameter           trouve les parametres morts.

    Rules               = @{

        # --- Formatage : accolades -------------------------------------
        # OnSameLine + NewLineAfter sur la fermante = Stroustrup. En OTBS, le
        # `else` remonterait coller la fermante, ce que ce depot ne fait pas.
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

        # --- Formatage : indentation et espaces ------------------------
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

            # $false, et ce n'est PAS un oubli : CheckOperator exige un espace
            # unique autour de `=`, ce qui defait l'alignement que
            # PSAlignAssignmentStatement pose juste en dessous. Les deux regles
            # se contredisent ; ce depot aligne, donc celle-ci cede.
            CheckOperator   = $false
        }

        # Les hashtables de ce depot sont alignees sur le `=` : la regle
        # entretient cet alignement au lieu de le defaire a chaque formatage.
        PSAlignAssignmentStatement = @{
            Enable         = $true
            CheckHashtable = $true
        }

        # Desactivee : la regle reclame de reecrire l'operateur `-eq` en `EQ`,
        # ce qui n'est pas une correction de casse mais un defaut connu de son
        # implementation.
        PSUseCorrectCasing         = @{
            Enable = $false
        }
    }
}
