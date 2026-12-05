#requires -Version 5.1
#requires -RunAsAdministrator
param(
    [string]$Python = 'python.exe',
    [Parameter(Mandatory = $true)][string]$PostgresBin,
    [string]$PostgresAdmin = 'postgres',
    [ValidateRange(1,65535)][int]$PostgresPort = 5432,
    [switch]$Demo
)
$ErrorActionPreference = 'Stop'
function Invoke-Checked {
    param([string]$Program, [string[]]$Arguments)
    & $Program @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Program failed ($LASTEXITCODE)." }
}
$root = Join-Path $env:LOCALAPPDATA 'SimplPOS-Pilot'
$server = Join-Path $root 'server'
$config = Join-Path $server '.env'
$taskName = 'SimplPOS Pilot Server'
$backupName = 'SimplPOS Pilot Backup'
$psql = Join-Path $PostgresBin 'psql.exe'
$shell = Join-Path $PSHOME 'powershell.exe'
$expectedPython = (Get-Content (Join-Path $PSScriptRoot 'python-version.txt') -Raw).Trim()
$actualPython = & $Python -c 'import sys, struct; print(f"{sys.version_info.major}.{sys.version_info.minor}-{struct.calcsize(chr(80))*8}")'
if ($LASTEXITCODE -ne 0 -or $actualPython -ne $expectedPython) {
    throw "Install matching Python first ($expectedPython)."
}
foreach ($tool in 'psql.exe', 'pg_dump.exe', 'pg_restore.exe') {
    if (-not (Test-Path (Join-Path $PostgresBin $tool) -PathType Leaf)) {
        throw "Missing PostgreSQL executable: $tool."
    }
}
if (Test-Path (Join-Path $root 'installed')) {
    throw "Pilot already installed at $root. This script supports initial installation only."
}
if (Get-NetTCPConnection -LocalPort 8000 -State Listen -ErrorAction SilentlyContinue) {
    throw 'Port 8000 is already in use.'
}
foreach ($path in $root, $server, (Join-Path $root 'logs'), (Join-Path $root 'backups'), (Join-Path $root 'cashier')) {
    New-Item -ItemType Directory -Path $path -Force | Out-Null
}
Copy-Item (Join-Path $PSScriptRoot 'server\*') $server -Recurse -Force
Copy-Item (Join-Path $PSScriptRoot 'cashier\*') (Join-Path $root 'cashier') -Recurse -Force
foreach ($file in 'run-server.ps1', 'launch-cashier.ps1', 'backup.ps1') {
    Copy-Item (Join-Path $PSScriptRoot $file) $root -Force
}
Set-Content (Join-Path $root 'postgres-bin.txt') $PostgresBin -Encoding UTF8

if (-not (Test-Path $config)) {
    $database = 'simplpos_' + [Guid]::NewGuid().ToString('N').Substring(0,12)
    $password = [Guid]::NewGuid().ToString('N') + [Guid]::NewGuid().ToString('N')
    $secret = [Guid]::NewGuid().ToString('N') + [Guid]::NewGuid().ToString('N')
    @(
        'DEBUG=False'
        "SECRET_KEY=$secret"
        "DATABASE_URL=postgresql://${database}:${password}@127.0.0.1:${PostgresPort}/${database}"
        'ALLOWED_HOSTS=127.0.0.1,localhost'
        'CORS_ALLOWED_ORIGINS=http://127.0.0.1:8000'
    ) | Set-Content -LiteralPath $config -Encoding Ascii
}
$db = [uri]((Get-Content $config | Where-Object { $_ -like 'DATABASE_URL=*' }) -replace '^DATABASE_URL=', '')
$credentials = $db.UserInfo.Split(':', 2)
$env:SIMPLPOS_PG_ROLE = $credentials[0]
$env:SIMPLPOS_PG_PASSWORD = $credentials[1]
try {
    $sql = @'
\getenv role_name SIMPLPOS_PG_ROLE
\getenv role_password SIMPLPOS_PG_PASSWORD
SELECT format('CREATE ROLE %I LOGIN PASSWORD %L', :'role_name', :'role_password')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'role_name')
\gexec
SELECT format('CREATE DATABASE %I OWNER %I', :'role_name', :'role_name')
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'role_name')
\gexec
'@
    $pgSecret = Read-Host 'PostgreSQL administrator password' -AsSecureString
    $env:PGPASSWORD = [System.Net.NetworkCredential]::new('', $pgSecret).Password
    $sql | & $psql -X -h 127.0.0.1 -p $db.Port -U $PostgresAdmin -d postgres -w -v ON_ERROR_STOP=1 -f -
    if ($LASTEXITCODE -ne 0) { throw 'Could not provision PostgreSQL.' }
} finally {
    Remove-Item Env:SIMPLPOS_PG_ROLE, Env:SIMPLPOS_PG_PASSWORD, Env:PGPASSWORD -ErrorAction SilentlyContinue
}

Invoke-Checked $Python @('-m', 'venv', (Join-Path $root 'venv'))
$venvPython = Join-Path $root 'venv\Scripts\python.exe'
Invoke-Checked $venvPython @('-m','pip','install','--no-index','--find-links',
    (Join-Path $PSScriptRoot 'wheels'),'-r',(Join-Path $server 'requirements.txt'),
    '-r',(Join-Path $server 'requirements-pilot.txt'))
Push-Location $server
try {
    Invoke-Checked $venvPython @('manage.py','migrate','--noinput')
    Invoke-Checked $venvPython @('manage.py','collectstatic','--noinput')
    $seedArgs = @('manage.py','seed')
    if ($Demo) { $seedArgs += '--demo' }
    Invoke-Checked $venvPython $seedArgs
    if (-not (Test-Path (Join-Path $root 'admin-created'))) {
        Write-Host 'Create the initial SimplPOS administrator.'
        Invoke-Checked $venvPython @('manage.py','createsuperuser')
        New-Item -ItemType File -Path (Join-Path $root 'admin-created') | Out-Null
    }
} finally {
    Pop-Location
}

$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$scriptArgs = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File'
$serverAction = New-ScheduledTaskAction -Execute $shell -Argument "$scriptArgs ""$root\run-server.ps1"""
$backupAction = New-ScheduledTaskAction -Execute $shell -Argument "$scriptArgs ""$root\backup.ps1"""
$serverSettings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$backupSettings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName $taskName -Action $serverAction -Principal $principal -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $user) -Settings $serverSettings -Force | Out-Null
Register-ScheduledTask -TaskName $backupName -Action $backupAction -Principal $principal -Trigger (New-ScheduledTaskTrigger -Daily -At '13:00') -Settings $backupSettings -Force | Out-Null
Start-ScheduledTask -TaskName $taskName

$ready = $false
for ($attempt = 0; $attempt -lt 30; $attempt++) {
    try {
        $probe = Invoke-RestMethod 'http://127.0.0.1:8000/_simplpos/ready' -TimeoutSec 2
        if ($probe.ready -eq $true -and $probe.app -eq 'simplpos-local') { $ready = $true; break }
    } catch {
        # Wait for the scheduled process and PostgreSQL.
    }
    Start-Sleep -Seconds 1
}
if (-not $ready) { throw "SimplPOS did not start. Check $root\logs\server.log." }

$desktop = [Environment]::GetFolderPath('Desktop')
$link = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $desktop 'SimplPOS Kassa.lnk'))
$link.TargetPath = $shell
$link.Arguments = "$scriptArgs ""$root\launch-cashier.ps1"""
$link.IconLocation = Join-Path $root 'cashier\simplpos_cashier.exe'
$link.Save()
New-Item -ItemType File -Path (Join-Path $root 'installed') | Out-Null
Start-ScheduledTask -TaskName $backupName
Write-Host "Installed. Open the SimplPOS Kassa shortcut or http://127.0.0.1:8000/."
