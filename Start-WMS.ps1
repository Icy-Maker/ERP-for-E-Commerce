[CmdletBinding()]
param([switch]$NoBrowser)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$logs = Join-Path $root 'logs'
New-Item -ItemType Directory -Path $logs -Force | Out-Null
$statePath = Join-Path $root 'runtime/processes.json'
$entryUrl = 'http://127.0.0.1:18556/#/login'
$backendUrl = 'http://127.0.0.1:18555/swagger/Base/swagger.json'
$frontendUrl = 'http://127.0.0.1:18556'
$startupLock = [Threading.Mutex]::new($false, 'Local\VcsWmsStartup18555_18556')
$locked = $false
$backend = $null
$frontend = $null
function Test-VcsEndpoint([string]$Url, [string]$Pattern) {
    try {
        $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200 -and $response.Content -match $Pattern
    } catch { return $false }
}
try {
    $locked = $startupLock.WaitOne(0)
    if (-not $locked) {
        Write-Output 'VCS is already starting. Its browser window will open when ready.'
        return
    }
    if ((Test-VcsEndpoint $backendUrl '"(openapi|swagger)"') -and (Test-VcsEndpoint $frontendUrl '<title>VCS</title>')) {
        Write-Output "VCS is already running: $entryUrl"
        if (-not $NoBrowser) { Start-Process $entryUrl }
        return
    }
    if (Test-Path -LiteralPath $statePath) {
        & (Join-Path $root 'Stop-WMS.ps1')
    }
    foreach ($relative in @('runtime/backend/LocalHost.dll', 'frontend/dist/index.html', 'frontend/node_modules/vite/bin/vite.js')) {
        if (-not (Test-Path -LiteralPath (Join-Path $root $relative))) { throw "Required VCS file is missing: $relative" }
    }
    $dotnet = (Get-Command dotnet.exe -ErrorAction Stop).Source
    $node = (Get-Command node.exe -ErrorAction Stop).Source
    foreach ($port in @(18555, 18556)) {
        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $port)
        try { $listener.Start() } catch { throw "Port $port is occupied by another process. No unrelated process was stopped." } finally { $listener.Stop() }
    }
    $backend = Start-Process -FilePath $dotnet -ArgumentList 'LocalHost.dll' -WorkingDirectory (Join-Path $root 'runtime/backend') -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $logs 'backend.out.log') -RedirectStandardError (Join-Path $logs 'backend.err.log')
    $frontend = Start-Process -FilePath $node -ArgumentList @('node_modules/vite/bin/vite.js', 'preview', '--host', '127.0.0.1', '--port', '18556', '--strictPort') -WorkingDirectory (Join-Path $root 'frontend') -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $logs 'frontend.out.log') -RedirectStandardError (Join-Path $logs 'frontend.err.log')
    @{backend=$backend.Id; frontend=$frontend.Id; backend_started=$backend.StartTime.ToString('o'); frontend_started=$frontend.StartTime.ToString('o'); started=(Get-Date -Format o)} | ConvertTo-Json | Set-Content -LiteralPath $statePath -Encoding utf8
    $ready = $false
    for ($i=0; $i -lt 60; $i++) {
        $backend.Refresh()
        $frontend.Refresh()
        if ($backend.HasExited -or $frontend.HasExited) { throw 'A VCS process exited during startup. See backend/frontend logs.' }
        if ((Test-VcsEndpoint $backendUrl '"(openapi|swagger)"') -and (Test-VcsEndpoint $frontendUrl '<title>VCS</title>')) {
            $ready = $true
            break
        }
        Start-Sleep -Milliseconds 500
    }
    if (-not $ready) { throw 'VCS startup timed out. See logs directory.' }
    Add-Content -LiteralPath (Join-Path $logs 'launcher.log') -Value ((Get-Date -Format o) + ' VCS ready; backend=' + $backend.Id + '; frontend=' + $frontend.Id)
    Write-Output "VCS is ready: $entryUrl"
    if (-not $NoBrowser) { Start-Process $entryUrl }
} catch {
    Add-Content -LiteralPath (Join-Path $logs 'launcher.log') -Value ((Get-Date -Format o) + ' ERROR: ' + $_.Exception.Message)
    if ($frontend) { Stop-Process -Id $frontend.Id -ErrorAction SilentlyContinue }
    if ($backend) { Stop-Process -Id $backend.Id -ErrorAction SilentlyContinue }
    if (($frontend -or $backend) -and (Test-Path -LiteralPath $statePath)) { Remove-Item -LiteralPath $statePath }
    throw
} finally {
    if ($locked) { $startupLock.ReleaseMutex() }
    $startupLock.Dispose()
}
