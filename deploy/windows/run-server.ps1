#requires -Version 5.1
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot 'server')
$env:DJANGO_SETTINGS_MODULE = 'config.settings'
& (Join-Path $PSScriptRoot 'venv\Scripts\python.exe') -u -m config.windows_pilot
exit $LASTEXITCODE
