# Build script for assembleApp with default signing config
$ErrorActionPreference = "Stop"

$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"

$hvigorw = "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat"
$project = "E:\workspace\read-listen"

Write-Host "=== Starting assembleApp build (default signing, release) ==="
Write-Host "JAVA_HOME: $env:JAVA_HOME"
Write-Host "DEVECO_SDK_HOME: $env:DEVECO_SDK_HOME"
Write-Host "Project: $project"
Write-Host ""

Set-Location $project

& $hvigorw assembleApp --mode project -p product=default -p buildMode=release --no-daemon --no-daemon

Write-Host ""
Write-Host "=== Build exit code: $LASTEXITCODE ==="
