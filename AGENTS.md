# AGENTS.md — PS-Python-Utilities

Reference file for AI agents working on this repository.
Read it in full before making any change.

## Project identity

| Field          | Value                                                                 |
| -------------- | --------------------------------------------------------------------- |
| **Name**       | PS-Python-Utilities                                                   |
| **Version**    | `ModuleVersion` in `PS-Python-Utilities/PS-Python-Utilities.psd1`     |
| **PowerShell** | 5.1 (Desktop) and 7.0+ (Core), Windows only                           |
| **License**    | MIT                                                                   |
| **PSGallery**  | <https://www.powershellgallery.com/packages/PS-Python-Utilities>      |

## Architecture

```text
PS-Python-Utilities/       published module: one manifest, one .psm1 that loads the .ps1 files
├── ProjectDetection.ps1   project and dependency files
├── VenvManagement.ps1     .venv creation and update
├── BuildManagement.ps1    builds through build.py
├── ProcessPool.ps1        Invoke-CommandPool: capped parallel execution
└── Tooling.ps1            uv / python availability, exclusion list
scripts/                   checks, package build, version
tests/                     Pester (*.Tests.ps1)
```

## Commands

```powershell
pwsh -NoProfile -File scripts/Invoke-Check.ps1         # every CI check
powershell -NoProfile -File scripts/Invoke-Check.ps1   # same under Windows PowerShell 5.1
pwsh -NoProfile -File scripts/Build-Package.ps1        # builds and verifies the package
```

## Conventions

- PowerShell sources in UTF-8 **with BOM** and CRLF.
- Stroustrup style, 4 spaces (`PSScriptAnalyzerSettings.psd1`).
- **5.1**-compatible code: no `??`, `?.`, ternary, `ForEach-Object -Parallel`
  or `ErrorMessage` on validation attributes.
- **No console output** in the module: structured results only.
- A public function must be added to `FunctionsToExport` in the manifest.
- No mandatory dependency.
- Commits: [Conventional Commits](https://www.conventionalcommits.org/en/),
  in lowercase, `type(scope): message`.

## Do not do without explicit approval

- Bump `ModuleVersion`: once merged into `main`, a new version is published to
  the PowerShell Gallery, where it can no longer be replaced.
- Change the workflows, move a tag or force a push.
- Add a dependency or remove an exported function.
