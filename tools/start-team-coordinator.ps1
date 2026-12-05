param([string]$BindAddress = '192.168.7.93', [int]$Port = 18765)
$ErrorActionPreference = 'Stop'
$existing = Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue
if ($existing) { throw "Port $Port is already in use; inspect its owner before starting another coordinator." }
$keyPath = Join-Path $PSScriptRoot 'team-key.txt'
if (-not (Test-Path -LiteralPath $keyPath)) {
    $bytes = New-Object byte[] 24
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try { $rng.GetBytes($bytes) } finally { $rng.Dispose() }
    [IO.File]::WriteAllText($keyPath, [Convert]::ToBase64String($bytes))
}
$env:WIP_TEAM_TOKEN = [IO.File]::ReadAllText($keyPath).Trim()
$python = (Get-Command python -ErrorAction Stop).Source
$server = Join-Path $PSScriptRoot 'team-coordinator.py'
try {
    $process = Start-Process -FilePath $python -ArgumentList @('"' + $server + '"', '--host', $BindAddress, '--port', $Port) -WindowStyle Hidden -PassThru
} finally {
    Remove-Item Env:WIP_TEAM_TOKEN -ErrorAction SilentlyContinue
}
Start-Sleep -Milliseconds 700
if ($process.HasExited) { throw 'Coordinator exited during startup. Check the selected address and Python installation.' }
Write-Host "Coordinator started on http://${BindAddress}:$Port (PID $($process.Id))."
Write-Host "Shared key saved in $keyPath"
