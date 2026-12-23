# Journal des modifications

Toutes les modifications notables de ce projet sont consignées ici.

Le format suit [Keep a Changelog](https://keepachangelog.com/fr/1.1.0/) et le
projet adhère au [versionnage sémantique](https://semver.org/lang/fr/).

## [Non publié]

## [0.1.0] - 2026-12-23

Première version.

### Ajouté

- Détection de projet Python : `Get-PythonProjectFile` (`pyproject.toml`, à
  défaut `uv.lock`), `Get-RequirementsFile` (`uv.lock`, à défaut
  `requirements.txt`), `Get-PythonBuildScriptFile`,
  `Test-ValidVirtualEnvironment`.
- Environnements virtuels : `Test-PythonProjectStatus`,
  `Get-VirtualEnvironmentInfo`, `New-PythonVirtualEnvironment`,
  `Update-PythonVirtualEnvironment`. Passe par `uv` s'il est installé, sinon
  par `python -m venv` et `pip`.
- Compilation par `build.py` : `Test-PythonBuildStatus`, `Get-PythonBuildInfo`,
  `Invoke-PythonBuild`.
- Planification sans exécution : `Get-PythonBuildCommand` et
  `Get-PythonUpdateCommand` renvoient la commande à lancer.
- `Invoke-CommandPool` : exécution parallèle de commandes `cmd.exe` sous
  plafond de concurrence, résultats dans l'ordre d'entrée.
- `Test-PythonAvailable`, `Test-UvAvailable`, `Get-DefaultExcludedFolders` et
  `Test-ShouldExcludeFolder`.
- Windows PowerShell 5.1 et PowerShell 7+, Windows uniquement.
