#requires -Version 5.1
param(
    [string]$Python = 'python.exe',
    [string]$Output = (Join-Path $PSScriptRoot 'out'),
    [switch]$StageOnly,
    [switch]$LocalService
)
$ErrorActionPreference = 'Stop'
function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program failed ($LASTEXITCODE)." }
}

$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$stage = Join-Path $Output ("SimplPOS-Pilot-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Path $stage | Out-Null
$server = New-Item -ItemType Directory -Path (Join-Path $stage 'server')
$wheels = New-Item -ItemType Directory -Path (Join-Path $stage 'wheels')
$backend = Join-Path $repo 'backend'
foreach ($file in 'apps', 'config', 'manage.py', 'requirements.txt') {
    Copy-Item (Join-Path $backend $file) $server.FullName -Recurse
}
Get-ChildItem $server.FullName -Directory -Recurse -Filter '__pycache__' |
    Remove-Item -Force -Recurse
Copy-Item (Join-Path $PSScriptRoot 'requirements.txt') (Join-Path $server.FullName 'requirements-pilot.txt')
Invoke-Checked $Python @('-m','pip','download','--only-binary=:all:','-r',
    (Join-Path $server.FullName 'requirements.txt'),'-r',
    (Join-Path $server.FullName 'requirements-pilot.txt'),'-d',$wheels.FullName)
$pythonTag = & $Python -c 'import sys, struct; print(f"{sys.version_info.major}.{sys.version_info.minor}-{struct.calcsize(chr(80))*8}")'
if ($LASTEXITCODE -ne 0) { throw 'Could not read the build Python version.' }
Set-Content (Join-Path $stage 'python-version.txt') $pythonTag -Encoding Ascii

Push-Location (Join-Path $repo 'admin')
$previousApi = $env:VITE_API_URL
try {
    $env:VITE_API_URL = '/api/v1/'
    Invoke-Checked 'npm.cmd' @('ci')
    Invoke-Checked 'npm.cmd' @('run','build')
    Copy-Item 'dist' (Join-Path $server.FullName 'web') -Recurse
} finally {
    $env:VITE_API_URL = $previousApi
    Pop-Location
}

Push-Location (Join-Path $repo 'desktop_pos')
try {
    Invoke-Checked 'flutter.bat' @('pub','get','--enforce-lockfile')
    $flutterArgs = @('build','windows','--release',
        '--dart-define=SIMPLPOS_API_URL=http://127.0.0.1:8000/api/v1/')
    if ($LocalService) { $flutterArgs += '--dart-define=SIMPLPOS_LOCAL_SERVICE=true' }
    Invoke-Checked 'flutter.bat' $flutterArgs
    Copy-Item 'build\windows\x64\runner\Release' (Join-Path $stage 'cashier') -Recurse
} finally {
    Pop-Location
}
foreach ($file in 'install.ps1','run-server.ps1','launch-cashier.ps1','backup.ps1','README.md') {
    Copy-Item (Join-Path $PSScriptRoot $file) $stage
}
if ($StageOnly) { return }
$archive = "$stage.zip"
Compress-Archive -LiteralPath $stage -DestinationPath $archive
Write-Host "Pilot package: $archive"
