#requires -Version 5.1
param(
    [Parameter(Mandatory = $true)][string]$PythonZip,
    [Parameter(Mandatory = $true)][string]$PostgresZip,
    [Parameter(Mandatory = $true)][string]$WinSW,
    [Parameter(Mandatory = $true)][string]$VcRedist,
    [Parameter(Mandatory = $true)][string]$InnoCompiler,
    [string]$Python = 'python.exe',
    [string]$Output = (Join-Path $PSScriptRoot '..\out')
)
$ErrorActionPreference = 'Stop'

function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program failed ($LASTEXITCODE)." }
}

$outputDir = (New-Item -ItemType Directory -Path $Output -Force).FullName
$work = (New-Item -ItemType Directory -Path (Join-Path $outputDir ([Guid]::NewGuid().ToString('N')))).FullName
try {
    & (Join-Path $PSScriptRoot '..\build.ps1') -Python $Python -Output $work -StageOnly -LocalService
    $stage = (Get-ChildItem $work -Filter 'SimplPOS-Pilot-*' -Directory | Select-Object -First 1).FullName
    $payload = (New-Item -ItemType Directory -Path (Join-Path $work 'payload')).FullName
    Copy-Item (Join-Path $stage 'server') $payload -Recurse
    Copy-Item (Join-Path $stage 'cashier') $payload -Recurse
    Copy-Item (Join-Path $PSScriptRoot 'service.xml') $payload
    Copy-Item (Join-Path $PSScriptRoot 'provision.py') $payload
    Copy-Item (Join-Path $PSScriptRoot 'backup.py') $payload
    Copy-Item (Resolve-Path $WinSW) (Join-Path $payload 'service.exe')
    Copy-Item (Resolve-Path $VcRedist) (Join-Path $payload 'vc_redist.x64.exe')

    $runtime = Join-Path $payload 'python'
    Expand-Archive -LiteralPath $PythonZip -DestinationPath $runtime
    $runtimePython = Join-Path $runtime 'python.exe'
    $tag = & $runtimePython -c 'import sys, struct; print(f"{sys.version_info.major}.{sys.version_info.minor}-{struct.calcsize(chr(80))*8}")'
    if ($LASTEXITCODE -ne 0 -or $tag -notlike '*-64' -or
        $tag -ne (Get-Content (Join-Path $stage 'python-version.txt') -Raw).Trim()) {
        throw 'The embedded Python and the build Python must use the same x64 version.'
    }
    $pth = Get-ChildItem $runtime -Filter 'python*._pth' | Select-Object -First 1
    $stdlib = Get-ChildItem $runtime -Filter 'python*.zip' | Select-Object -First 1
    if (-not $pth -or -not $stdlib) { throw 'Use the official Windows embeddable Python ZIP.' }
    Set-Content -LiteralPath $pth.FullName @($stdlib.Name, '.', '..\server', 'Lib\site-packages', 'import site') -Encoding Ascii
    Invoke-Checked $Python @('-m','pip','install','--no-index','--find-links',
        (Join-Path $stage 'wheels'), '--target',(Join-Path $runtime 'Lib\site-packages'),
        '-r',(Join-Path $payload 'server\requirements.txt'),
        '-r',(Join-Path $payload 'server\requirements-pilot.txt'))
    Invoke-Checked $runtimePython @('-c','import django, psycopg, waitress, whitenoise')
    $priorSecret = $env:SECRET_KEY
    try {
        $env:SECRET_KEY = [Guid]::NewGuid().ToString('N') + [Guid]::NewGuid().ToString('N')
        Invoke-Checked $runtimePython @((Join-Path $payload 'server\manage.py'),'collectstatic','--noinput')
    } finally {
        $env:SECRET_KEY = $priorSecret
    }

    $postgresExtract = Join-Path $work 'postgres-extracted'
    Expand-Archive -LiteralPath $PostgresZip -DestinationPath $postgresExtract
    $pgCtl = Get-ChildItem $postgresExtract -Filter 'pg_ctl.exe' -Recurse | Select-Object -First 1
    if (-not $pgCtl -or $pgCtl.Directory.Name -ne 'bin') {
        throw 'Provide a PostgreSQL x64 binary ZIP containing bin\pg_ctl.exe.'
    }
    $pgRoot = $pgCtl.Directory.Parent.FullName
    foreach ($path in 'bin\initdb.exe','bin\pg_dump.exe','bin\pg_restore.exe','lib','share') {
        if (-not (Test-Path (Join-Path $pgRoot $path))) { throw "Incomplete PostgreSQL distribution: $path is missing." }
    }
    Copy-Item $pgRoot (Join-Path $payload 'postgres') -Recurse
    Invoke-Checked (Resolve-Path $InnoCompiler).Path @(
        "/DPayload=$payload", "/O$outputDir", (Join-Path $PSScriptRoot 'SimplPOS.iss'))
    Write-Host "Installer: $(Join-Path $outputDir 'SimplPOS-Setup-x64.exe')"
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force
}
