# run-tests.ps1 — Forced verification gate for 听书 app
# Builds both haps, installs, runs ohosTest via aa test, parses results.
# Exits 0 only if ALL tests pass. Exits non-zero on any failure.
# Usage: .\run-tests.ps1
# Mandated by docs/01-workflow.md 阶段 5（测试）和阶段 7（门禁）before claiming tests pass.

param(
  [string]$DeviceId = ""
)

$ErrorActionPreference = "Stop"

# === Paths ===
$HVIGORW = "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat"
$HDC     = "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
$APPDIR  = "E:\workspace\read-listen"
$MAIN_HAP  = "$APPDIR\entry\build\default\outputs\default\entry-default-signed.hap"
$TEST_HAP  = "$APPDIR\entry\build\default\outputs\ohosTest\entry-ohosTest-signed.hap"
$BUNDLE  = "com.legadoTeam.app"
$MODULE  = "entry_test"

# === Env ===
$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:PATH = "E:\soft\DevEco Studio\jbr\bin;$env:PATH"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"

function HdcShell([string]$cmd) {
  if ($DeviceId) { & $HDC -t $DeviceId shell $cmd }
  else { & $HDC shell $cmd }
}

# === Step 1: Build main hap ===
Write-Host "=== Step 1: Build main hap ===" -ForegroundColor Cyan
& $HVIGORW assembleHap --mode module -p product=default -p buildMode=debug --no-daemon 2>&1 | Select-Object -Last 5
if ($LASTEXITCODE -ne 0) { Write-Host "FAIL: main hap build failed" -ForegroundColor Red; exit 1 }
if (-not (Test-Path $MAIN_HAP)) { Write-Host "FAIL: main hap not found at $MAIN_HAP" -ForegroundColor Red; exit 1 }
Write-Host "OK: main hap built" -ForegroundColor Green

# === Step 2: Build ohosTest hap ===
Write-Host "=== Step 2: Build ohosTest hap ===" -ForegroundColor Cyan
& $HVIGORW assembleHap --mode module -p module=entry@ohosTest -p product=default -p buildMode=debug --no-daemon 2>&1 | Select-Object -Last 5
if ($LASTEXITCODE -ne 0) { Write-Host "FAIL: ohosTest hap build failed" -ForegroundColor Red; exit 1 }
if (-not (Test-Path $TEST_HAP)) { Write-Host "FAIL: ohosTest hap not found at $TEST_HAP" -ForegroundColor Red; exit 1 }
Write-Host "OK: ohosTest hap built" -ForegroundColor Green

# === Step 3: Check device ===
Write-Host "=== Step 3: Check device ===" -ForegroundColor Cyan
$targets = & $HDC list targets 2>&1
if ($targets -match "Empty" -or $targets.Trim() -eq "") {
  Write-Host "FAIL: No device connected. Connect device and retry." -ForegroundColor Red
  exit 1
}
Write-Host "OK: device connected" -ForegroundColor Green

# === Step 4: Install both haps ===
Write-Host "=== Step 4: Install haps ===" -ForegroundColor Cyan
HdcShell "aa force-stop $BUNDLE" 2>&1 | Out-Null
& $HDC install -r $MAIN_HAP 2>&1 | Select-String "install"
if ($DeviceId) { & $HDC -t $DeviceId install -r $TEST_HAP 2>&1 | Select-String "install" }
else { & $HDC install -r $TEST_HAP 2>&1 | Select-String "install" }
Write-Host "OK: haps installed" -ForegroundColor Green

# === Step 5: Run aa test ===
Write-Host "=== Step 5: Run ohosTest via aa test ===" -ForegroundColor Cyan
HdcShell "hilog -r" 2>&1 | Out-Null
$output = HdcShell "aa test -b $BUNDLE -m $MODULE -s unittest OpenHarmonyTestRunner -s timeout 15000" 2>&1
$output | Out-File -FilePath "$env:TEMP\ohos-test-output.log" -Encoding utf8

# === Step 6: Parse results ===
Write-Host "=== Step 6: Parse results ===" -ForegroundColor Cyan
$summaryLine = $output | Select-String 'OHOS_REPORT_RESULT: stream=Tests run: (\d+), Failure: (\d+), Error: (\d+), Pass: (\d+), Ignore: (\d+)'
if (-not $summaryLine) {
  Write-Host "FAIL: No OHOS_REPORT_RESULT found in output" -ForegroundColor Red
  Write-Host "Raw output (last 500 chars): $($output -join "`n" | Select-Object -Last 1)" -ForegroundColor Yellow
  exit 1
}

$m = $summaryLine.Matches[0]
$total   = [int]$m.Groups[1].Value
$failure = [int]$m.Groups[2].Value
$errCount = [int]$m.Groups[3].Value
$pass    = [int]$m.Groups[4].Value
$ignore  = [int]$m.Groups[5].Value

$codeLine = $output | Select-String 'OHOS_REPORT_CODE: (-?\d+)'
$exitCode = if ($codeLine) { [int]$codeLine.Matches[0].Groups[1].Value } else { -99 }

Write-Host ""
Write-Host "==================== RESULTS ====================" -ForegroundColor Cyan
Write-Host "  Total: $total | Pass: $pass | Fail: $failure | Error: $errCount | Ignore: $ignore"
Write-Host "  OHOS_REPORT_CODE: $exitCode"
Write-Host "=================================================" -ForegroundColor Cyan

# Show failing test names if any
if ($failure -gt 0 -or $errCount -gt 0) {
  Write-Host ""
  Write-Host "FAILING TESTS:" -ForegroundColor Red
  $currentTest = ''
  $currentClass = ''
  foreach ($line in $output) {
    if ($line -match 'test=(.+?)$') { $currentTest = $matches[1].Trim() }
    if ($line -match 'class=(.+?)$') { $currentClass = $matches[1].Trim() }
    if ($line -match 'STATUS_CODE: -2' -or $line -match 'STATUS_CODE: -1') {
      $errLine = $output | Where-Object { $_ -match 'stream=Error' } | Select-Object -First 1
      Write-Host "  FAIL: $currentClass.$currentTest"
    }
  }
}

if ($exitCode -eq 0 -and $failure -eq 0 -and $errCount -eq 0) {
  Write-Host ""
  Write-Host "ALL TESTS PASSED" -ForegroundColor Green
  exit 0
} else {
  Write-Host ""
  Write-Host "TESTS FAILED ($failure failures, $errCount errors)" -ForegroundColor Red
  exit 1
}
