# build_icon_verify.ps1 - Compile-verify after icon replacement
$ErrorActionPreference = "Stop"

$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"
$env:PATH = "$env:JAVA_HOME\bin;$env:PATH"

Write-Host "=== Icon Replacement Build Verification ==="
Write-Host "JAVA_HOME=$env:JAVA_HOME"
Write-Host "DEVECO_SDK_HOME=$env:DEVECO_SDK_HOME"

Set-Location "E:\workspace\read-listen"

# Clean previous build outputs to force icon reprocessing
Write-Host "Cleaning build/outputs..."
if (Test-Path "build\outputs") { Remove-Item -Recurse -Force "build\outputs" }
if (Test-Path "entry\build") { Remove-Item -Recurse -Force "entry\build" }

# Run hvigorw assembleHap (no hdc, no device interaction)
$hvigorw = "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat"
Write-Host "Running: $hvigorw --mode module -p module=entry@default -p product=default assembleHap --no-daemon"
& $hvigorw --mode module -p module=entry@default -p product=default assembleHap --no-daemon 2>&1
$exitCode = $LASTEXITCODE
Write-Host "Build exit code: $exitCode"
exit $exitCode
