$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    dotnet build tools/LocalHost/LocalHost.csproj -c Release --ignore-failed-sources
    if ($LASTEXITCODE) { throw 'LocalHost build failed' }
    Copy-Item -Path 'tools/LocalHost/bin/Release/net7.0/LocalHost*' -Destination 'runtime/backend'
    Copy-Item -LiteralPath 'tools/LocalHost/bin/Release/net7.0/Aliyun.OSS.Core.dll' -Destination 'runtime/backend'
    Copy-Item -Path 'tools/LocalHost/bin/Release/net7.0/Knowledge' -Destination 'runtime/backend' -Recurse -Force
    Push-Location frontend
    try {
        npm run build
        if ($LASTEXITCODE) { throw 'Frontend build failed' }
    } finally { Pop-Location }
} finally { Pop-Location }
