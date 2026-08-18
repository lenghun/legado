# Compile script for read-listen HarmonyOS project
$ErrorActionPreference = "Stop"

$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"
$env:PATH = "$env:JAVA_HOME\bin;$env:PATH"

Write-Host "JAVA_HOME=$env:JAVA_HOME"
Write-Host "DEVECO_SDK_HOME=$env:DEVECO_SDK_HOME"

Set-Location "E:\workspace\read-listen"

# Run hvigorw assembleHap
$hvigorw = "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat"
Write-Host "Running: $hvigorw assembleHap --no-daemon"
& $hvigorw assembleHap --no-daemon --mode module -p product=default 2>&1
$exitCode = $LASTEXITCODE
Write-Host "Build exit code: $exitCode"
exit $exitCode
