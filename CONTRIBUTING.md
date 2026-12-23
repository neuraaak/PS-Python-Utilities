# Contribuer à PS-Python-Utilities

Toute contribution passe par une **pull request** vers `main`, documentation
comprise. Seul le propriétaire du dépôt peut pousser directement sur `main`.

## Démarrer

1. Vérifier les issues et pull requests existantes. Pour un changement
   important, discuter du comportement attendu avant de le coder.
2. Créer une branche depuis `main` à jour, limitée à un seul sujet.
3. Installer les outils de développement, dans **chacun** des deux moteurs
   (Windows PowerShell 5.1 et PowerShell 7) :

   ```powershell
   Install-Module Pester -MinimumVersion 5.5.0 -MaximumVersion 5.99.99 -Scope CurrentUser -Force -SkipPublisherCheck
   Install-Module PSScriptAnalyzer -Scope CurrentUser -Force
   ```

4. Facultatif : activer les hooks git avec [pre-commit](https://pre-commit.com/)
   (`pre-commit install`). Ils lancent les mêmes contrôles que la CI, sous
   PowerShell 7.

## Vérifier

```powershell
pwsh -NoProfile -File scripts/Invoke-Check.ps1
powershell -NoProfile -File scripts/Invoke-Check.ps1
```

Ce script enchaîne les contrôles rejoués par la CI sur les deux moteurs ;
`-Task` en isole un :

| Tâche      | Contrôle                                                     |
| ---------- | ------------------------------------------------------------ |
| `Encoding` | BOM UTF-8 sur toutes les sources PowerShell                  |
| `Version`  | Version du manifeste décrite dans `CHANGELOG.md` et `ReleaseNotes` |
| `Lint`     | PSScriptAnalyzer, échec sur la sévérité `Error`              |
| `Test`     | Suite Pester                                                 |

Pour vérifier le package lui-même (PowerShell 7.4+) :

```powershell
pwsh -NoProfile -File scripts/Build-Package.ps1
```

## Règles du projet

- Une fonction publique s'ajoute à `FunctionsToExport` du manifeste, sinon
  elle n'est pas visible à l'import.
- Le code reste compatible Windows PowerShell 5.1.
- Une correction de bug vient avec un test qui échoue sans elle.
- Un changement de comportement met à jour le README et `CHANGELOG.md`.

## Ouvrir la pull request

Les messages de commit suivent
[Conventional Commits](https://www.conventionalcommits.org/fr/) : les notes de
release en sont tirées. La description indique le problème, le changement
proposé, la façon de le vérifier et les contrôles non lancés, avec la raison.

Pour une faille de sécurité, suivre [SECURITY.md](SECURITY.md) plutôt que
d'ouvrir une issue publique.
