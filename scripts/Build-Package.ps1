<#
.SYNOPSIS
    Construit le package NuGet de PS-Python-Utilities et vérifie qu'il s'installe.

.DESCRIPTION
    Produit PS-Python-Utilities.<version>.nupkg, celui qui est publié sur la
    PowerShell Gallery et joint à la release GitHub. Le dossier du module est
    copié dans un répertoire temporaire pour y ajouter LICENSE, que la licence
    MIT impose de distribuer avec le code.

    Le package est ensuite installé depuis un dépôt local jetable, puis importé
    par un processus PowerShell 7 neuf ET par un processus Windows PowerShell
    5.1 neuf : un fichier oublié ou un export manquant se voit ici, pas après
    une publication irréversible.

    Demande PowerShell 7.4+ et Microsoft.PowerShell.PSResourceGet 1.1.0+ : ce
    sont des outils de construction, pas des prérequis du module.

.PARAMETER OutputPath
    Dossier de sortie, créé au besoin. Par défaut : dist/ à la racine du dépôt.

.EXAMPLE
    pwsh -NoProfile -File scripts/Build-Package.ps1
#>
#Requires -Version 7.4
[CmdletBinding()]
param(
    [string]$OutputPath = (Join-Path -Path $PSScriptRoot -ChildPath '..' -AdditionalChildPath 'dist')
)

$ErrorActionPreference = 'Stop'
Import-Module -Name Microsoft.PowerShell.PSResourceGet -MinimumVersion 1.1.0

$moduleName = 'PS-Python-Utilities'
$root = Split-Path -Path $PSScriptRoot -Parent
$temp = Join-Path -Path ([System.IO.Path]::GetTempPath()) -ChildPath "$moduleName-$([guid]::NewGuid().ToString('N'))"
$stage = Join-Path -Path $temp -ChildPath 'stage' -AdditionalChildPath $moduleName
$feed = Join-Path -Path $temp -ChildPath 'feed'
$saved = Join-Path -Path $temp -ChildPath 'saved'
$repository = "$moduleName-verify-$PID"

New-Item -ItemType Directory -Force -Path $OutputPath, (Split-Path -Path $stage -Parent), $feed, $saved | Out-Null
$OutputPath = (Resolve-Path -LiteralPath $OutputPath).Path

try {
    Copy-Item -LiteralPath (Join-Path -Path $root -ChildPath $moduleName) -Destination $stage -Recurse
    Copy-Item -LiteralPath (Join-Path -Path $root -ChildPath 'LICENSE') -Destination (Join-Path -Path $stage -ChildPath 'LICENSE.txt')

    $manifest = Import-PowerShellDataFile -LiteralPath (Join-Path -Path $stage -ChildPath "$moduleName.psd1")
    $version = $manifest.ModuleVersion
    $package = Join-Path -Path $OutputPath -ChildPath "$moduleName.$version.nupkg"
    if (Test-Path -LiteralPath $package) { Remove-Item -LiteralPath $package }

    Compress-PSResource -Path $stage -DestinationPath $OutputPath
    if (-not (Test-Path -LiteralPath $package)) {
        throw "Package attendu introuvable : $package"
    }

    # Installation dans un dossier jetable : l'environnement du poste ne bouge pas.
    Copy-Item -LiteralPath $package -Destination $feed
    Register-PSResourceRepository -Name $repository -Uri $feed -Trusted
    Save-PSResource -Name $moduleName -Version $version -Repository $repository -Path $saved -TrustRepository

    $installed = Join-Path -Path $saved -ChildPath $moduleName -AdditionalChildPath $version
    if (-not (Test-Path -LiteralPath (Join-Path -Path $installed -ChildPath 'LICENSE.txt'))) {
        throw 'LICENSE.txt absent du package.'
    }

    $installedManifest = Join-Path -Path $installed -ChildPath "$moduleName.psd1"
    $probe = "`$ErrorActionPreference = 'Stop'; Import-Module '$installedManifest'; (Get-Module '$moduleName').ExportedFunctions.Keys"
    # Le module cible les deux moteurs : l'import se vérifie dans chacun.
    $engines = [ordered]@{
        'PowerShell 7'           = { & pwsh -NoProfile -NonInteractive -Command $probe }
        'Windows PowerShell 5.1' = { & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $probe }
    }
    foreach ($engine in $engines.Keys) {
        $exported = @(& $engines[$engine])
        if ($LASTEXITCODE -ne 0) {
            throw "Import du package en échec sous $engine : $($exported -join [Environment]::NewLine)"
        }

        $missing = @($manifest.FunctionsToExport | Where-Object { $_ -notin $exported })
        if ($missing.Count -gt 0) {
            throw "Fonctions absentes du package installé sous $engine : $($missing -join ', ')"
        }
    }

    Write-Host "Package vérifié ($($manifest.FunctionsToExport.Count) fonctions) : $package"
}
finally {
    if (Get-PSResourceRepository -Name $repository -ErrorAction SilentlyContinue) {
        Unregister-PSResourceRepository -Name $repository
    }
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
