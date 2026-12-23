<#
.SYNOPSIS
    PS-Python-Utilities - Python project detection, virtual environments, builds.

.DESCRIPTION
    Loads every .ps1 file of this folder. The manifest's FunctionsToExport
    decides what is public.

    Contract: no console output. Every function returns a structured result
    and leaves display and logging to the caller.

.NOTES
    Author:  Neuraaak
    License: MIT

.EXAMPLE
    Import-Module PS-Python-Utilities
#>

Set-StrictMode -Version Latest

Get-ChildItem -Path $PSScriptRoot -Filter '*.ps1' -File | Sort-Object Name | ForEach-Object {
    . $_.FullName
}
