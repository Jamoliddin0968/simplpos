#requires -Version 5.1
$ErrorActionPreference = 'Stop'
try {
    $task = Get-ScheduledTask -TaskName 'SimplPOS Pilot Server'
    if ($task.State -ne 'Running') { Start-ScheduledTask -InputObject $task }
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        try {
            $ready = Invoke-RestMethod 'http://127.0.0.1:8000/_simplpos/ready' -TimeoutSec 2
        } catch {
            $ready = $null
        }
        if ($ready.ready -eq $true -and $ready.app -eq 'simplpos-local') {
            Start-Process -FilePath (Join-Path $PSScriptRoot 'cashier\simplpos_cashier.exe')
            exit 0
        }
        Start-Sleep -Seconds 1
    }
    throw 'The local API or PostgreSQL did not become ready. Check logs\server.log and PostgreSQL.'
} catch {
    Add-Type -AssemblyName System.Windows.Forms
    [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'SimplPOS', 'OK', 'Error')
    exit 1
}
