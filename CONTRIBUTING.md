# Contributing to PS-Python-Utilities

Every contribution goes through a **pull request** to `main`, documentation
included. Only the repository owner can push directly to `main`.

## Getting started

1. Check the existing issues and pull requests. For a significant change,
   discuss the expected behavior before coding it.
2. Create a branch from an up-to-date `main`, limited to a single topic.
3. Install the development tools in **each** of the two engines
   (Windows PowerShell 5.1 and PowerShell 7):

   ```powershell
   Install-Module Pester -MinimumVersion 5.5.0 -MaximumVersion 5.99.99 -Scope CurrentUser -Force -SkipPublisherCheck
   Install-Module PSScriptAnalyzer -Scope CurrentUser -Force
   ```

4. Optional: enable the git hooks with [pre-commit](https://pre-commit.com/)
   (`pre-commit install`). They run the same checks as CI, under
   PowerShell 7.

## Checking your changes

```powershell
pwsh -NoProfile -File scripts/Invoke-Check.ps1
powershell -NoProfile -File scripts/Invoke-Check.ps1
```

This script runs all the checks that CI replays on both engines; `-Task` runs
a single one:

| Task       | Check                                                        |
| ---------- | ------------------------------------------------------------ |
| `Encoding` | UTF-8 BOM on every PowerShell source                         |
| `Version`  | Manifest version described in `CHANGELOG.md` and `ReleaseNotes` |
| `Lint`     | PSScriptAnalyzer, fails on `Error` severity                  |
| `Test`     | Pester suite                                                 |

To verify the package itself (PowerShell 7.4+):

```powershell
pwsh -NoProfile -File scripts/Build-Package.ps1
```

## Project rules

- A public function must be added to `FunctionsToExport` in the manifest,
  otherwise it is not visible on import.
- The code stays compatible with Windows PowerShell 5.1.
- A bug fix comes with a test that fails without it.
- A behavior change updates the README and `CHANGELOG.md`.

## Opening the pull request

Commit messages follow
[Conventional Commits](https://www.conventionalcommits.org/en/): the release
notes are generated from them. The description states the problem, the proposed
change, how to verify it, and any checks not run, with the reason.

For a security vulnerability, follow [SECURITY.md](SECURITY.md) instead of
opening a public issue.
