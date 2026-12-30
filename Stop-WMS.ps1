[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$statePath = Join-Path $PSScriptRoot 'runtime/processes.json'
if (-not (Test-Path -LiteralPath $statePath)) { Write-Output 'No managed WMS processes.'; return }
$state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
foreach ($name in @('frontend', 'backend')) {
    $processId = $state.$name
    $process = Get-Process -Id $processId -ErrorAction SilentlyContinue
    if ($process) {
        $expected = if ($name -eq 'frontend') { 'node' } else { 'dotnet' }
        $recordedStart = $state.PSObject.Properties[$name + '_started']
        $sameStart = if ($recordedStart) {
            [Math]::Abs(($process.StartTime - [datetime]$recordedStart.Value).TotalSeconds) -lt 1
        } else {
            $process.StartTime -ge ([datetime]$state.started).AddSeconds(-30) -and $process.StartTime -le ([datetime]$state.started).AddSeconds(5)
        }
        if ($process.ProcessName -ne $expected -or -not $sameStart) {
            throw "Process $processId does not match the saved WMS process. Refusing to stop it."
        }
        Stop-Process -Id $processId
        if (-not $process.WaitForExit(10000)) { throw "Timed out stopping WMS process $processId." }
    }
}
Remove-Item -LiteralPath $statePath
Write-Output 'VC WMS stopped. Database and files preserved.'
