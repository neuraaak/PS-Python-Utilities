# PS-Python-Utilities

[![PSGallery version](https://img.shields.io/powershellgallery/v/PS-Python-Utilities?style=flat&label=PSGallery&logo=powershell&logoColor=white&cacheSeconds=900)](https://www.powershellgallery.com/packages/PS-Python-Utilities)
[![PowerShell versions](https://img.shields.io/badge/PowerShell-5.1%20%7C%207%2B-5391FE?style=flat&logo=powershell&logoColor=white&cacheSeconds=900)](https://github.com/PowerShell/PowerShell)
[![License](https://img.shields.io/badge/license-MIT-green?style=flat&logo=github&logoColor=white&cacheSeconds=900)](https://github.com/neuraaak/PS-Python-Utilities/blob/main/LICENSE)
[![CI](https://img.shields.io/github/actions/workflow/status/neuraaak/PS-Python-Utilities/02-tag-sync.yml?branch=main&style=flat&label=ci&logo=githubactions&logoColor=white&cacheSeconds=900)](https://github.com/neuraaak/PS-Python-Utilities/actions/workflows/02-tag-sync.yml?query=branch%3Amain)
[![linter](https://img.shields.io/badge/linter-PSScriptAnalyzer-5391FE?style=flat&logoColor=white&cacheSeconds=900)](https://github.com/PowerShell/PSScriptAnalyzer)
[![tests](https://img.shields.io/badge/tests-Pester-0A9EDC?style=flat&logoColor=white&cacheSeconds=900)](https://github.com/pester/Pester)

_Reusable PowerShell module for Python projects: detection, virtual environments, builds._

PowerShell module for managing Python projects: project detection, virtual
environments and builds through `build.py`. It runs on
**Windows PowerShell 5.1** and **PowerShell 7+**, on **Windows only**
(it drives `cmd.exe` and `.venv\Scripts`).

## Contents

```txt
PS-Python-Utilities/       the module
├── ProjectDetection.ps1   pyproject.toml, uv.lock, requirements.txt, build.py
├── VenvManagement.ps1     .venv creation and update
├── BuildManagement.ps1    builds through build.py
├── ProcessPool.ps1        parallel execution of the planned commands
└── Tooling.ps1            uv / python availability, excluded folders
tests/                     Pester suite
```

## Requirements

- Windows PowerShell **5.1** or PowerShell **7.0+**.
- [`uv`](https://docs.astral.sh/uv/) or `python` in the `PATH`. `uv` is used
  when available. Otherwise, the module uses `python -m venv` and `pip`.

## Installation

> Not yet published to the PowerShell Gallery. In the meantime, import the
> manifest from a clone:
> `Import-Module .\PS-Python-Utilities\PS-Python-Utilities.psd1`.

```powershell
Install-Module -Name PS-Python-Utilities -Scope CurrentUser
Import-Module PS-Python-Utilities
```

## Functions

| Function                          | Purpose                                                            |
| --------------------------------- | ------------------------------------------------------------------ |
| `Get-PythonProjectFile`           | `pyproject.toml`, falling back to `uv.lock`, or `$null`            |
| `Get-RequirementsFile`            | `uv.lock`, falling back to `requirements.txt`, or `$null`          |
| `Get-PythonBuildScriptFile`       | `build.py`, or `$null`                                             |
| `Test-ValidVirtualEnvironment`    | `.venv` present with its `python.exe`                              |
| `Test-PythonProjectStatus`        | project file found, `.venv` present                                |
| `Get-VirtualEnvironmentInfo`      | `.venv` paths (activation, `python.exe`, `pip.exe`)                |
| `New-PythonVirtualEnvironment`    | creates the `.venv` (`uv venv`, falling back to `python -m venv`)  |
| `Get-PythonUpdateCommand`         | plans the dependency update without running it                     |
| `Update-PythonVirtualEnvironment` | updates the dependencies (`uv sync`, `uv pip` or `pip`)            |
| `Test-PythonBuildStatus`          | `build.py` and `.venv` present                                     |
| `Get-PythonBuildInfo`             | build paths (`build.py`, `.venv`, `build` folder)                  |
| `Get-PythonBuildCommand`          | plans the build without running it                                 |
| `Invoke-PythonBuild`              | runs `build.py` in the `.venv` (`uv run`, falling back to `python`) |
| `Invoke-CommandPool`              | runs `cmd.exe` commands in parallel, under a cap                   |
| `Test-PythonAvailable`            | `python` in the `PATH`                                             |
| `Test-UvAvailable`                | `uv` in the `PATH`                                                 |
| `Get-DefaultExcludedFolders`      | list of folders excluded by default                                |
| `Test-ShouldExcludeFolder`        | whether a folder name matches the list (wildcards accepted)        |

## Contract

**No console output.** Every function returns a structured result, and display
is left to the caller. A failure does not throw an exception: it comes back
with `Success = $false` (or `CanRun = $false`) and a `Message` that gives the
reason.

```powershell
$result = New-PythonVirtualEnvironment -FolderPath 'C:\Dev\my-project' -Silent
if (-not $result.Success) { Write-Warning $result.Message }
```

Without `-Silent`, each command opens its own console. With `-Silent`, the
window is hidden and the output captured.

### Planning without running

`Get-PythonBuildCommand` and `Get-PythonUpdateCommand` perform every check, then
return the command line without running it. `Invoke-CommandPool` then runs the
commands of several projects in parallel:

```powershell
$jobs = foreach ($dir in Get-ChildItem 'C:\Dev' -Directory) {
    $plan = Get-PythonBuildCommand -FolderPath $dir.FullName
    if ($plan.CanRun) {
        @{ Name = $dir.Name; Command = $plan.Command; Environment = $plan.Environment }
    }
}
$results = @(Invoke-CommandPool -Jobs @($jobs) -MaxConcurrency 4 -OnCompleted {
        param($r) Write-Host "$($r.Name): $(if ($r.Success) { 'OK' } else { $r.Message })"
    })
```

`Environment` enforces `PYTHONIOENCODING=utf-8`. When its output is redirected,
Python falls back to the ANSI code page (cp1252) and stops at the first
character it cannot write.

### The process pool

`Invoke-CommandPool` starts up to `-MaxConcurrency` `cmd.exe /c` processes
(4 by default) and starts the next job as soon as a slot frees up. These are
external processes that the calling thread waits for: no runspace, no job, and
the same code on 5.1 and 7.

- Results are returned **in input order**, not in completion order: `Success`,
  `ExitCode`, `Message`, `Output`, `ErrorOutput`, durations.
- `-OnCompleted` and `-OnProgress` are the hooks for display. They run in the
  calling thread.
- `-ShowWindow` opens one console per job. On failure, it waits for a key press
  before closing, but the slot is freed without waiting.

### Excluded folders

Folders whose name appears in `Get-DefaultExcludedFolders` (`node_modules`,
`.venv`, `build`, `dist`, `*.egg-info`, …) are rejected. This avoids treating a
technical folder as a project during a recursive scan.
`New-PythonVirtualEnvironment -ExclusionList` replaces this list;
`-ExclusionList @()` disables the exclusions.

### Rejected paths

A path that contains a `%...%` sequence (`C:\Dev\%TEMP%`) is rejected with a
`Message`: `cmd.exe` would replace it with the environment variable, even inside
quotes.

## Development

```powershell
pwsh -NoProfile -File scripts/Invoke-Check.ps1         # CI checks
powershell -NoProfile -File scripts/Invoke-Check.ps1   # same under 5.1
pwsh -NoProfile -File scripts/Build-Package.ps1        # builds and verifies the package
```

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE).
