# PS-Python-Utilities

[![PSGallery version](https://img.shields.io/powershellgallery/v/PS-Python-Utilities?style=flat&label=PSGallery&logo=powershell&logoColor=white&cacheSeconds=900)](https://www.powershellgallery.com/packages/PS-Python-Utilities)
[![PowerShell versions](https://img.shields.io/badge/PowerShell-5.1%20%7C%207%2B-5391FE?style=flat&logo=powershell&logoColor=white&cacheSeconds=900)](https://github.com/PowerShell/PowerShell)
[![License](https://img.shields.io/badge/license-MIT-green?style=flat&logo=github&logoColor=white&cacheSeconds=900)](https://github.com/neuraaak/PS-Python-Utilities/blob/main/LICENSE)
[![CI](https://img.shields.io/github/actions/workflow/status/neuraaak/PS-Python-Utilities/02-tag-sync.yml?branch=main&style=flat&label=ci&logo=githubactions&logoColor=white&cacheSeconds=900)](https://github.com/neuraaak/PS-Python-Utilities/actions/workflows/02-tag-sync.yml?query=branch%3Amain)
[![linter](https://img.shields.io/badge/linter-PSScriptAnalyzer-5391FE?style=flat&logoColor=white&cacheSeconds=900)](https://github.com/PowerShell/PSScriptAnalyzer)
[![tests](https://img.shields.io/badge/tests-Pester-0A9EDC?style=flat&logoColor=white&cacheSeconds=900)](https://github.com/pester/Pester)

_Reusable PowerShell module for Python projects: detection, virtual environments, builds._

Module PowerShell pour gérer des projets Python : détection de projet,
environnements virtuels et compilation par `build.py`. Il tourne sous
**Windows PowerShell 5.1** et **PowerShell 7+**, sous **Windows uniquement**
(il pilote `cmd.exe` et `.venv\Scripts`).

## Contenu

```txt
PS-Python-Utilities/       le module
├── ProjectDetection.ps1   pyproject.toml, uv.lock, requirements.txt, build.py
├── VenvManagement.ps1     création et mise à jour du .venv
├── BuildManagement.ps1    compilation par build.py
├── ProcessPool.ps1        exécution parallèle des commandes planifiées
└── Tooling.ps1            présence de uv / python, dossiers exclus
tests/                     suite Pester
```

## Prérequis

- Windows PowerShell **5.1** ou PowerShell **7.0+**.
- [`uv`](https://docs.astral.sh/uv/) ou `python` dans le `PATH`. `uv` est
  utilisé s'il est là. Sinon, le module passe par `python -m venv` et `pip`.

## Installation

> Pas encore publié sur la PowerShell Gallery. En attendant, importer le
> manifeste depuis un clone :
> `Import-Module .\PS-Python-Utilities\PS-Python-Utilities.psd1`.

```powershell
Install-Module -Name PS-Python-Utilities -Scope CurrentUser
Import-Module PS-Python-Utilities
```

## Fonctions

| Fonction                          | Rôle                                                               |
| --------------------------------- | ------------------------------------------------------------------ |
| `Get-PythonProjectFile`           | `pyproject.toml`, à défaut `uv.lock`, ou `$null`                   |
| `Get-RequirementsFile`            | `uv.lock`, à défaut `requirements.txt`, ou `$null`                 |
| `Get-PythonBuildScriptFile`       | `build.py`, ou `$null`                                             |
| `Test-ValidVirtualEnvironment`    | `.venv` présent avec son `python.exe`                              |
| `Test-PythonProjectStatus`        | fichier projet trouvé, `.venv` présent                             |
| `Get-VirtualEnvironmentInfo`      | chemins du `.venv` (activation, `python.exe`, `pip.exe`)           |
| `New-PythonVirtualEnvironment`    | crée le `.venv` (`uv venv`, à défaut `python -m venv`)             |
| `Get-PythonUpdateCommand`         | planifie la mise à jour des dépendances, sans l'exécuter           |
| `Update-PythonVirtualEnvironment` | met à jour les dépendances (`uv sync`, `uv pip` ou `pip`)          |
| `Test-PythonBuildStatus`          | `build.py` et `.venv` présents                                     |
| `Get-PythonBuildInfo`             | chemins de compilation (`build.py`, `.venv`, dossier `build`)      |
| `Get-PythonBuildCommand`          | planifie la compilation, sans l'exécuter                           |
| `Invoke-PythonBuild`              | lance `build.py` dans le `.venv` (`uv run`, à défaut `python`)     |
| `Invoke-CommandPool`              | exécute des commandes `cmd.exe` en parallèle, sous plafond         |
| `Test-PythonAvailable`            | `python` dans le `PATH`                                            |
| `Test-UvAvailable`                | `uv` dans le `PATH`                                                |
| `Get-DefaultExcludedFolders`      | liste des dossiers exclus par défaut                               |
| `Test-ShouldExcludeFolder`        | un nom de dossier correspond-il à la liste (jokers acceptés)       |

## Contrat

**Aucune sortie console.** Chaque fonction renvoie un résultat structuré, et
l'affichage revient à l'appelant. Un échec ne lève pas d'exception : il revient
avec `Success = $false` (ou `CanRun = $false`) et un `Message` qui en donne la
raison.

```powershell
$result = New-PythonVirtualEnvironment -FolderPath 'C:\Dev\mon-projet' -Silent
if (-not $result.Success) { Write-Warning $result.Message }
```

Sans `-Silent`, chaque commande ouvre sa propre console. Avec `-Silent`, la
fenêtre est masquée et la sortie capturée.

### Planifier sans exécuter

`Get-PythonBuildCommand` et `Get-PythonUpdateCommand` font toutes les
vérifications, puis renvoient la ligne de commande sans la lancer.
`Invoke-CommandPool` exécute ensuite les commandes de plusieurs projets en
parallèle :

```powershell
$jobs = foreach ($dir in Get-ChildItem 'C:\Dev' -Directory) {
    $plan = Get-PythonBuildCommand -FolderPath $dir.FullName
    if ($plan.CanRun) {
        @{ Name = $dir.Name; Command = $plan.Command; Environment = $plan.Environment }
    }
}
$results = @(Invoke-CommandPool -Jobs @($jobs) -MaxConcurrency 4 -OnCompleted {
        param($r) Write-Host "$($r.Name) : $(if ($r.Success) { 'OK' } else { $r.Message })"
    })
```

`Environment` impose `PYTHONIOENCODING=utf-8`. Quand sa sortie est redirigée,
Python retombe sur la page de code ANSI (cp1252) et s'arrête au premier
caractère qu'elle ne sait pas écrire.

### Le pool de process

`Invoke-CommandPool` lance jusqu'à `-MaxConcurrency` process `cmd.exe /c`
(4 par défaut) et démarre le travail suivant dès qu'un créneau se libère. Ce
sont des process externes que le thread appelant attend : ni runspace ni job,
et le même code en 5.1 et en 7.

- Les résultats sont renvoyés **dans l'ordre d'entrée**, pas dans l'ordre de
  fin : `Success`, `ExitCode`, `Message`, `Output`, `ErrorOutput`, durées.
- `-OnCompleted` et `-OnProgress` sont les points d'accroche de l'affichage.
  Ils s'exécutent dans le thread appelant.
- `-ShowWindow` ouvre une console par travail. En cas d'échec, elle attend
  une touche avant de se fermer, mais le créneau est libéré sans attendre.

### Dossiers exclus

Les dossiers dont le nom figure dans `Get-DefaultExcludedFolders`
(`node_modules`, `.venv`, `build`, `dist`, `*.egg-info`, …) sont refusés.
Cela évite de traiter un dossier technique comme un projet lors d'un parcours
récursif. `New-PythonVirtualEnvironment -ExclusionList` remplace cette liste ;
`-ExclusionList @()` désactive les exclusions.

### Chemins refusés

Un chemin qui contient une séquence `%...%` (`C:\Dev\%TEMP%`) est refusé avec un
`Message` : `cmd.exe` la remplacerait par la variable d'environnement, même
entre guillemets.

## Développement

```powershell
pwsh -NoProfile -File scripts/Invoke-Check.ps1         # contrôles de la CI
powershell -NoProfile -File scripts/Invoke-Check.ps1   # idem sous 5.1
pwsh -NoProfile -File scripts/Build-Package.ps1        # construit et vérifie le package
```

Voir [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

[MIT](LICENSE).
