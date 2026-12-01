# run-all-tests.ps1 - One-click full pipeline automated test script
# Build main module -> Build test module -> Install -> Run tests -> Output summary
# Exit code: 0 = all pass, 1 = any failure
# Usage: .\run-all-tests.ps1 [-DeviceId 127.0.0.1:5555]

param(
  [string]$DeviceId = "127.0.0.1:5555",
  [switch]$SkipBuild
)

# Use Continue so stderr from native commands doesn't halt the script
$ErrorActionPreference = "Continue"

# ============================================================================
# === Config ===
# ============================================================================
$HVIGORW = "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat"
$HDC     = "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
$APPDIR  = "E:\workspace\read-listen"
$MAIN_HAP = "$APPDIR\entry\build\default\outputs\default\entry-default-signed.hap"
$TEST_HAP = "$APPDIR\entry\build\default\outputs\ohosTest\entry-ohosTest-signed.hap"
$BUNDLE  = "com.opensource.audiobook"
$MODULE  = "entry_test"
$TEST_CLASS = "OpenHarmonyTestRunner"
$TEST_TIMEOUT_MS = 300000

$LOG_DIR = "$APPDIR\test-reports"
$TIMESTAMP = Get-Date -Format "yyyyMMdd_HHmmss"
$BUILD_LOG = "$LOG_DIR\build_main_$TIMESTAMP.log"
$TEST_BUILD_LOG = "$LOG_DIR\build_test_$TIMESTAMP.log"
$TEST_LOG = "$LOG_DIR\test_run_$TIMESTAMP.log"

# ============================================================================
# === Step 0: Environment ===
# ============================================================================
Write-Host ""
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  run-all-tests.ps1 - Full Pipeline Automated Test" -ForegroundColor Cyan
Write-Host "  Time: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host ""

Write-Host "[Step 0] Setting up environment..." -ForegroundColor Yellow
$env:JAVA_HOME = "E:\soft\DevEco Studio\jbr"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"
$env:PATH = "E:\soft\DevEco Studio\jbr\bin;" + $env:PATH
Write-Host "  JAVA_HOME = $env:JAVA_HOME"
Write-Host "  DEVECO_SDK_HOME = $env:DEVECO_SDK_HOME"
Write-Host "  HVIGORW = $HVIGORW"
Write-Host "  HDC = $HDC"
Write-Host "  BUNDLE = $BUNDLE"
Write-Host "  DEVICE = $DeviceId"

if (-not (Test-Path $LOG_DIR)) { New-Item -ItemType Directory -Path $LOG_DIR -Force | Out-Null }
Write-Host "  LOG_DIR = $LOG_DIR"
Write-Host ""

# === Step 1: Build main module (assembleHap) ===
if (-not $SkipBuild) {
# === Step 1: Build main module (assembleHap) ===
# ============================================================================
Write-Host "[Step 1] Build main module (assembleHap)..." -ForegroundColor Yellow
$buildStartTime = Get-Date

# Capture both stdout and stderr, merge them
$mainBuildOutput = & $HVIGORW assembleHap --mode module -p product=default -p buildMode=debug --no-daemon 2>&1
$mainBuildExit = $LASTEXITCODE
$mainBuildOutput | Out-File -FilePath $BUILD_LOG -Encoding utf8

$buildDuration = ((Get-Date) - $buildStartTime).TotalSeconds
Write-Host "  Build duration: $([math]::Round($buildDuration, 1))s"

if ($mainBuildExit -ne 0) {
  Write-Host "  [FAIL] Main module build failed (exit=$mainBuildExit)" -ForegroundColor Red
  Write-Host ""
  Write-Host "=== Full Build Output ===" -ForegroundColor Red
  $mainBuildOutput | ForEach-Object { Write-Host $_ }
  Write-Host ""
  Write-Host "Full log: $BUILD_LOG" -ForegroundColor Yellow
  exit 1
}

if (-not (Test-Path $MAIN_HAP)) {
  Write-Host "  [FAIL] Main hap not found: $MAIN_HAP" -ForegroundColor Red
  exit 1
}

$hapSize = [math]::Round((Get-Item $MAIN_HAP).Length / 1KB, 1)
Write-Host "  [OK] Main module built successfully (${hapSize}KB)" -ForegroundColor Green
Write-Host ""

# ============================================================================
# === Step 2: Build test module (ohosTest assembleHap) ===
# ============================================================================
Write-Host "[Step 2] Build test module (ohosTest assembleHap)..." -ForegroundColor Yellow
$testBuildStartTime = Get-Date

$testBuildOutput = & $HVIGORW --mode module -p module=entry@ohosTest -p product=default assembleHap --no-daemon 2>&1
$testBuildExit = $LASTEXITCODE
$testBuildOutput | Out-File -FilePath $TEST_BUILD_LOG -Encoding utf8

$testBuildDuration = ((Get-Date) - $testBuildStartTime).TotalSeconds
Write-Host "  Build duration: $([math]::Round($testBuildDuration, 1))s"

if ($testBuildExit -ne 0) {
  Write-Host "  [FAIL] Test module build failed (exit=$testBuildExit)" -ForegroundColor Red
  Write-Host ""
  Write-Host "=== Full Build Output ===" -ForegroundColor Red
  $testBuildOutput | ForEach-Object { Write-Host $_ }
  Write-Host ""
  Write-Host "Full log: $TEST_BUILD_LOG" -ForegroundColor Yellow
  exit 1
}

if (-not (Test-Path $TEST_HAP)) {
  Write-Host "  [FAIL] Test hap not found: $TEST_HAP" -ForegroundColor Red
  exit 1
}

$testHapSize = [math]::Round((Get-Item $TEST_HAP).Length / 1KB, 1)
Write-Host "  [OK] Test module built successfully (${testHapSize}KB)" -ForegroundColor Green
Write-Host ""

# ============================================================================
}
# === Step 3: Check device ===
# ============================================================================
Write-Host "[Step 3] Check device connection..." -ForegroundColor Yellow
$targets = & $HDC list targets 2>&1
Write-Host "  Available devices: $targets"

$deviceFound = $false
foreach ($t in $targets) {
  $t = $t.Trim()
  if ($t -eq $DeviceId) { $deviceFound = $true; break }
}
if (-not $deviceFound) {
  $firstTarget = ($targets | Where-Object { $_.Trim() -ne "" -and $_.Trim() -ne "[Empty]" } | Select-Object -First 1)
  if ($firstTarget) {
    $DeviceId = $firstTarget.Trim()
    $deviceFound = $true
    Write-Host "  Using first available device: $DeviceId"
  }
}
if (-not $deviceFound) {
  Write-Host "  [FAIL] No device connected" -ForegroundColor Red
  exit 1
}
Write-Host "  [OK] Device connected: $DeviceId" -ForegroundColor Green
Write-Host ""

# ============================================================================
# === hdc helper ===
# ============================================================================
function HdcShell([string]$cmd) {
  return & $HDC -t $DeviceId shell $cmd 2>&1
}

# ============================================================================
# === Step 4: Stop app + cleanup ===
# ============================================================================
Write-Host "[Step 4] Stop app..." -ForegroundColor Yellow
HdcShell "aa force-stop $BUNDLE" 2>&1 | Out-Null
Start-Sleep -Seconds 1
Write-Host "  [OK] App stopped" -ForegroundColor Green
Write-Host ""

# ============================================================================
# === Step 5/6: Install haps（失败即卸载重试，仍失败则退出）===
# ============================================================================
# 为什么不再用 `$LASTEXITCODE -eq 0` 判成功：hdc install 打印 error 行时退出码也可能是 0，
# 旧写法会在安装失败后继续跑测试，最后报「module name is not found」，把安装问题伪装成测试问题。
function Install-Hap([string]$Path, [string]$Label) {
  $out = & $HDC -t $DeviceId install -r $Path 2>&1
  foreach ($line in $out) { Write-Host "  $line" }
  $ok = (($out -join "`n") -match 'install bundle successfully|install\s+success')
  if (-not $ok) {
    Write-Host "  [WARN] $Label install failed; uninstall + retry once (覆盖安装签名不一致常见于换签名/换设备)" -ForegroundColor Yellow
    & $HDC -t $DeviceId uninstall $BUNDLE 2>&1 | Out-Null
    Start-Sleep -Seconds 2
    $out = & $HDC -t $DeviceId install -r $Path 2>&1
    foreach ($line in $out) { Write-Host "  $line" }
    $ok = (($out -join "`n") -match 'install bundle successfully|install\s+success')
  }
  if (-not $ok) {
    Write-Host "  [FAIL] $Label install failed" -ForegroundColor Red
    exit 1
  }
  Write-Host "  [OK] $Label installed" -ForegroundColor Green
}

Write-Host "[Step 5] Install main hap..." -ForegroundColor Yellow
Install-Hap $MAIN_HAP "Main hap"
Write-Host ""

Write-Host "[Step 6] Install test hap..." -ForegroundColor Yellow
Install-Hap $TEST_HAP "Test hap"
Write-Host ""

# ============================================================================
# === Step 7: Run tests (aa test) ===
# ============================================================================
Write-Host "[Step 7] Run tests (aa test)..." -ForegroundColor Yellow
Write-Host "  Bundle: $BUNDLE"
Write-Host "  Module: $MODULE"
Write-Host "  Runner: $TEST_CLASS"
Write-Host "  Timeout: $($TEST_TIMEOUT_MS / 1000)s"
Write-Host ""

# Clear hilog buffer
HdcShell "hilog -r" 2>&1 | Out-Null
Start-Sleep -Seconds 1

# Run tests
# Use -s unittest with the correct testrunner path (NOT /ets/test/ which fails with useNormalizedOHMUrl)
# The testRunner is registered in module.json5 as OpenHarmonyTestRunner at ./ets/testrunner/OpenHarmonyTestRunner.ets
$testStartTime = Get-Date
$testOutput = HdcShell "aa test -b $BUNDLE -m $MODULE -s unittest /ets/testrunner/OpenHarmonyTestRunner -s timeout $TEST_TIMEOUT_MS" 2>&1
$testDuration = ((Get-Date) - $testStartTime).TotalSeconds

# Save full test output
$testOutput | Out-File -FilePath $TEST_LOG -Encoding utf8
Write-Host "  Test duration: $([math]::Round($testDuration, 1))s"
Write-Host "  Full log: $TEST_LOG"
Write-Host ""

# ============================================================================
# === Step 8: Parse results ===
# ============================================================================
Write-Host "[Step 8] Parse test results..." -ForegroundColor Yellow

$outputText = $testOutput -join "`n"

# Match OHOS_REPORT_RESULT
$summaryMatch = [regex]::Match($outputText, 'OHOS_REPORT_RESULT:\s*stream=Tests run:\s*(\d+),\s*Failure:\s*(\d+),\s*Error:\s*(\d+),\s*Pass:\s*(\d+),\s*Ignore:\s*(\d+)')

if (-not $summaryMatch.Success) {
  $summaryMatch = [regex]::Match($outputText, 'Tests run:\s*(\d+)[,\s]+Failure[s]?:\s*(\d+)[,\s]+Error[s]?:\s*(\d+)[,\s]+Pass(?:ed)?:\s*(\d+)[,\s]+Ignore[d]?:\s*(\d+)')
}

$codeMatch = [regex]::Match($outputText, 'OHOS_REPORT_CODE:\s*(-?\d+)')
$reportCode = if ($codeMatch.Success) { [int]$codeMatch.Groups[1].Value } else { -99 }

if ($summaryMatch.Success) {
  $total    = [int]$summaryMatch.Groups[1].Value
  $failure  = [int]$summaryMatch.Groups[2].Value
  $errCount = [int]$summaryMatch.Groups[3].Value
  $pass     = [int]$summaryMatch.Groups[4].Value
  $ignore   = [int]$summaryMatch.Groups[5].Value
} else {
  Write-Host "  [WARN] Standard OHOS_REPORT_RESULT not found, trying alternative parse..." -ForegroundColor Yellow

  # Count STATUS_CODE lines
  $status0 = ($testOutput | Select-String 'STATUS_CODE: 0' -AllMatches).Count
  $statusNeg1 = ($testOutput | Select-String 'STATUS_CODE: -1' -AllMatches).Count
  $statusNeg2 = ($testOutput | Select-String 'STATUS_CODE: -2' -AllMatches).Count

  $total = $status0 + $statusNeg1 + $statusNeg2
  $pass = $status0
  $failure = $statusNeg2
  $errCount = $statusNeg1
  $ignore = 0

  if ($total -eq 0) {
    Write-Host "  [FAIL] Cannot parse test results from output" -ForegroundColor Red
    Write-Host ""
    Write-Host "=== Test Output (last 2000 chars) ===" -ForegroundColor Yellow
    $tail = $outputText
    if ($tail.Length -gt 2000) { $tail = $tail.Substring($tail.Length - 2000) }
    Write-Host $tail
    Write-Host ""
    Write-Host "Full log: $TEST_LOG" -ForegroundColor Yellow
    exit 1
  }
}

# ============================================================================
# === Step 9: Summary ===
# ============================================================================
Write-Host ""
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "                     TEST RESULT SUMMARY" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Total:     $total" -ForegroundColor White
Write-Host "  Pass:      $pass" -ForegroundColor Green
Write-Host "  Fail:      $failure" -ForegroundColor Red
Write-Host "  Error:     $errCount" -ForegroundColor Red
Write-Host "  Ignore:    $ignore" -ForegroundColor Yellow
Write-Host "  Code:      $reportCode"
Write-Host "  Duration:  $([math]::Round($testDuration, 1))s"
Write-Host ""

# Extract failing test details
if ($failure -gt 0 -or $errCount -gt 0) {
  Write-Host "----------------------------------------------------------------" -ForegroundColor Red
  Write-Host "  Failing Tests:" -ForegroundColor Red
  Write-Host "----------------------------------------------------------------" -ForegroundColor Red

  $currentClass = ""
  $currentTest = ""
  $failDetails = @()

  foreach ($line in $testOutput) {
    $lineStr = "$line"
    if ($lineStr -match 'class=([^\s]+)') { $currentClass = $matches[1] }
    if ($lineStr -match 'test=([^\s]+)') { $currentTest = $matches[1] }
    if ($lineStr -match 'stream=(Error|Fail)' -or $lineStr -match 'STATUS_CODE: -[12]') {
      $failDetails += "  FAIL: $currentClass.$currentTest"
    }
  }

  if ($failDetails.Count -gt 0) {
    $failDetails | Select-Object -Unique | ForEach-Object { Write-Host $_ -ForegroundColor Red }
  } else {
    $failLines = $testOutput | Where-Object { "$_" -match '(?i)(fail|error|exception)' -and "$_" -notmatch 'Tests run:' }
    if ($failLines) {
      $failLines | Select-Object -First 30 | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    } else {
      Write-Host "  (Could not extract specific failing test names, see full log)" -ForegroundColor Yellow
    }
  }

  Write-Host ""
  Write-Host "  Full log: $TEST_LOG" -ForegroundColor Yellow
  Write-Host ""
}

Write-Host "================================================================" -ForegroundColor Cyan
$passRate = if ($total -gt 0) { [math]::Round($pass / $total * 100, 1) } else { 0 }
if ($pass -eq $total) {
  Write-Host "  Pass Rate: $passRate% ($pass / $total)" -ForegroundColor Green
} else {
  Write-Host "  Pass Rate: $passRate% ($pass / $total)" -ForegroundColor Yellow
}
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host ""

# ============================================================================
# === Exit code ===
# ============================================================================
if ($failure -eq 0 -and $errCount -eq 0 -and $total -gt 0) {
  Write-Host "  ALL TESTS PASSED" -ForegroundColor Green
  Write-Host ""
  exit 0
} else {
  Write-Host "  TESTS FAILED ($failure failures, $errCount errors)" -ForegroundColor Red
  Write-Host ""
  exit 1
}
