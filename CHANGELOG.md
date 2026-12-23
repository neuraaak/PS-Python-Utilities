# Changelog

All notable changes to this project are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and
the project adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.1] - 2026-12-23

### Changed

- `Invoke-CommandPool -ShowWindow`: the message shown in the console of a failed
  job is now in English, like the rest of the repository.

## [0.1.0] - 2026-12-23

First release.

### Added

- Python project detection: `Get-PythonProjectFile` (`pyproject.toml`, falling
  back to `uv.lock`), `Get-RequirementsFile` (`uv.lock`, falling back to
  `requirements.txt`), `Get-PythonBuildScriptFile`,
  `Test-ValidVirtualEnvironment`.
- Virtual environments: `Test-PythonProjectStatus`,
  `Get-VirtualEnvironmentInfo`, `New-PythonVirtualEnvironment`,
  `Update-PythonVirtualEnvironment`. Uses `uv` when it is installed, otherwise
  `python -m venv` and `pip`.
- Builds through `build.py`: `Test-PythonBuildStatus`, `Get-PythonBuildInfo`,
  `Invoke-PythonBuild`.
- Planning without execution: `Get-PythonBuildCommand` and
  `Get-PythonUpdateCommand` return the command to run.
- `Invoke-CommandPool`: parallel execution of `cmd.exe` commands under a
  concurrency cap, with results in input order.
- `Test-PythonAvailable`, `Test-UvAvailable`, `Get-DefaultExcludedFolders` and
  `Test-ShouldExcludeFolder`.
- Windows PowerShell 5.1 and PowerShell 7+, Windows only.
