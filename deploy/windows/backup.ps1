#requires -Version 5.1
$ErrorActionPreference = 'Stop'
$bin = (Get-Content (Join-Path $PSScriptRoot 'postgres-bin.txt') -Raw).Trim()
$config = Join-Path $PSScriptRoot 'server\.env'
$db = [uri]((Get-Content $config | Where-Object { $_ -like 'DATABASE_URL=*' }) -replace '^DATABASE_URL=', '')
$credentials = $db.UserInfo.Split(':', 2)
$target = Join-Path $PSScriptRoot ('backups\simplpos-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '.dump')
$temp = "$target.partial"
$env:PGPASSWORD = $credentials[1]
try {
    & (Join-Path $bin 'pg_dump.exe') -w -h 127.0.0.1 -p $db.Port -U $credentials[0] -d ($db.AbsolutePath.TrimStart('/')) -Fc -f $temp
    if ($LASTEXITCODE -ne 0) { throw 'pg_dump failed.' }
    & (Join-Path $bin 'pg_restore.exe') --list $temp | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Backup archive validation failed.' }
    Move-Item -LiteralPath $temp -Destination $target
} finally {
    Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
    if (Test-Path $temp) { Remove-Item -LiteralPath $temp }
}
