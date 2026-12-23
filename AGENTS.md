# AGENTS.md — PS-Python-Utilities

Fichier de référence pour les agents IA travaillant sur ce dépôt.
Lire entièrement avant toute modification.

## Identité du projet

| Champ          | Valeur                                                                |
| -------------- | --------------------------------------------------------------------- |
| **Nom**        | PS-Python-Utilities                                                   |
| **Version**    | `ModuleVersion` de `PS-Python-Utilities/PS-Python-Utilities.psd1`     |
| **PowerShell** | 5.1 (Desktop) et 7.0+ (Core), Windows uniquement                      |
| **Licence**    | MIT                                                                   |
| **PSGallery**  | <https://www.powershellgallery.com/packages/PS-Python-Utilities>      |

## Architecture

```text
PS-Python-Utilities/       module publié : un manifeste, un .psm1 qui charge les .ps1
├── ProjectDetection.ps1   fichiers projet et dépendances
├── VenvManagement.ps1     création et mise à jour du .venv
├── BuildManagement.ps1    compilation par build.py
├── ProcessPool.ps1        Invoke-CommandPool : exécution parallèle sous plafond
└── Tooling.ps1            présence de uv / python, liste d'exclusion
scripts/                   contrôles, construction du package, version
tests/                     Pester (*.Tests.ps1)
```

## Commandes

```powershell
pwsh -NoProfile -File scripts/Invoke-Check.ps1         # tous les contrôles de la CI
powershell -NoProfile -File scripts/Invoke-Check.ps1   # idem sous Windows PowerShell 5.1
pwsh -NoProfile -File scripts/Build-Package.ps1        # construit et vérifie le package
```

## Conventions

- Sources PowerShell en UTF-8 **avec BOM** et CRLF.
- Style Stroustrup, 4 espaces (`PSScriptAnalyzerSettings.psd1`).
- Code compatible **5.1** : pas de `??`, `?.`, ternaire, `ForEach-Object -Parallel`
  ni `ErrorMessage` sur les attributs de validation.
- **Aucune sortie console** dans le module : résultats structurés uniquement.
- Une fonction publique s'ajoute à `FunctionsToExport` du manifeste.
- Aucune dépendance obligatoire.
- Commits : [Conventional Commits](https://www.conventionalcommits.org/fr/),
  en minuscules, `type(scope): message`.

## À ne pas faire sans accord explicite

- Monter `ModuleVersion` : fusionnée sur `main`, une nouvelle version est
  publiée sur la PowerShell Gallery, où elle ne peut plus être remplacée.
- Modifier les workflows, déplacer un tag ou forcer un push.
- Ajouter une dépendance ou retirer une fonction exportée.
