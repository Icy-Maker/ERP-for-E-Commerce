[CmdletBinding()]
param([switch]$NoBrowser)

$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$backendDir = Join-Path $root 'runtime\backend'
$frontendDir = Join-Path $root 'frontend'
$logs = Join-Path $root 'logs'
$statePath = Join-Path $root 'runtime\demo-processes.json'
$entryUrl = 'http://127.0.0.1:19556/#/login'
$backendUrl = 'http://127.0.0.1:19555/swagger/Base/swagger.json'
$frontendUrl = 'http://127.0.0.1:19556'

New-Item -ItemType Directory -Path $logs -Force | Out-Null

function Test-DemoEndpoint([string]$Url, [string]$Pattern = '') {
    try {
        $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200 -and ([string]::IsNullOrEmpty($Pattern) -or $response.Content -match $Pattern)
    } catch { return $false }
}

function Test-DemoPort([int]$Port) {
    try {
        $client = [Net.Sockets.TcpClient]::new('127.0.0.1', $Port)
        $client.Dispose()
        return $true
    } catch { return $false }
}

if (Test-DemoPort 19555 -and (Test-DemoEndpoint $frontendUrl '<title>VCS</title>')) {
    Write-Output "VC-ERP DEMO is already running: $entryUrl"
    if (-not $NoBrowser) { Start-Process $entryUrl }
    exit 0
}

if (Test-Path -LiteralPath $statePath) { & (Join-Path $root 'Stop-DEMO.ps1') }
foreach ($relative in @('runtime/backend/LocalHost.dll', 'frontend/dist/index.html', 'frontend/node_modules/vite/bin/vite.js')) {
    if (-not (Test-Path -LiteralPath (Join-Path $root $relative))) { throw "Required DEMO file is missing: $relative" }
}

$dotnet = (Get-Command dotnet.exe -ErrorAction Stop).Source
$node = (Get-Command node.exe -ErrorAction Stop).Source
foreach ($port in @(19555, 19556)) {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $port)
    try { $listener.Start() } catch { throw "DEMO port $port is occupied. No unrelated process was stopped." } finally { $listener.Stop() }
}

$backend = Start-Process -FilePath $dotnet -ArgumentList 'LocalHost.dll' -WorkingDirectory $backendDir -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput (Join-Path $logs 'demo-backend.out.log') -RedirectStandardError (Join-Path $logs 'demo-backend.err.log')
$frontend = Start-Process -FilePath $node -Environment @{ VCS_PROXY_TARGET = 'http://127.0.0.1:19555' } `
    -ArgumentList @('node_modules/vite/bin/vite.js', 'preview', '--host', '127.0.0.1', '--port', '19556', '--strictPort') `
    -WorkingDirectory $frontendDir -WindowStyle Hidden -PassThru `
    -RedirectStandardOutput (Join-Path $logs 'demo-frontend.out.log') -RedirectStandardError (Join-Path $logs 'demo-frontend.err.log')
@{backend=$backend.Id; frontend=$frontend.Id; started=(Get-Date -Format o)} | ConvertTo-Json | Set-Content -LiteralPath $statePath -Encoding utf8

try {
    for ($i = 0; $i -lt 60; $i++) {
        $backend.Refresh(); $frontend.Refresh()
        if ($backend.HasExited -or $frontend.HasExited) { throw 'A DEMO process exited during startup. See logs.' }
        if ((Test-DemoPort 19555) -and (Test-DemoEndpoint $frontendUrl '<title>VCS</title>')) {
            Write-Output "VC-ERP DEMO is ready: $entryUrl"
            if (-not $NoBrowser) { Start-Process $entryUrl }
            exit 0
        }
        Start-Sleep -Milliseconds 500
    }
    throw 'DEMO startup timed out. See logs directory.'
} catch {
    & (Join-Path $root 'Stop-DEMO.ps1')
    throw
}
