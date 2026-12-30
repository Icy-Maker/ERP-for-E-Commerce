[CmdletBinding()]
param()

$ErrorActionPreference = 'SilentlyContinue'
$root = $PSScriptRoot
$statePath = Join-Path $root 'runtime\demo-processes.json'
if (Test-Path -LiteralPath $statePath) {
    $state = Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json
    foreach ($id in @($state.backend, $state.frontend)) {
        if ($id) { Stop-Process -Id ([int]$id) -Force }
    }
    Remove-Item -LiteralPath $statePath -Force
}
Write-Output 'VC-ERP DEMO stopped.'
