# build.ps1 - Universal build script for read-listen HarmonyOS project
# Modes:
#   -Mode hap  (default): Build hap with zidong signing (for device testing)
#   -Mode app : Build release .app with default signing (for production release)
#   -Mode test: Build ohosTest module hap
# Exit codes: 0 = success, 1 = failure
# Usage:
#   .\build.ps1              # default hap mode
#   .\build.ps1 -Mode app    # release app
#   .\build.ps1 -Mode test   # ohosTest

param(
  [ValidateSet("hap","app","test")]
  [string]$Mode = "hap"
)

$ErrorActionPreference = "Continue"

# ============================================================================
# === Config ===
# ============================================================================
$HVIGORW      = "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat"
$HDC          = "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
$APPDIR       = "E:\workspace\read-listen"
$LOG_DIR      = "$APPDIR\test-reports"
$TIMESTAMP    = Get-Date -Format "yyyyMMdd_HHmmss"
$BUILD_LOG    = "$LOG_DIR\build_${Mode}_$TIMESTAMP.log"
$MAIN_HAP     = "$APPDIR\entry\build\default\outputs\default\entry-default-signed.hap"
$TEST_HAP     = "$APPDIR\entry\build\default\outputs\ohosTest\entry-ohosTest-signed.hap"
$RELEASE_APP  = "$APPDIR\build\outputs\default\read-listen-default-signed.app"

# ============================================================================
# === Step 0: Environment ===
# ============================================================================
Write-Host ""
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  build.ps1 - Build Mode: $Mode" -ForegroundColor Cyan
Write-Host "  Time: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host ""

Write-Host "[Step 0] Setting up environment..." -ForegroundColor Yellow
$env:JAVA_HOME       = "E:\soft\DevEco Studio\jbr"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"
$env:PATH            = "E:\soft\DevEco Studio\jbr\bin;" + $env:PATH
Write-Host "  JAVA_HOME       = $env:JAVA_HOME"
Write-Host "  DEVECO_SDK_HOME = $env:DEVECO_SDK_HOME"
Write-Host "  HVIGORW         = $HVIGORW"
Write-Host "  Project         = $APPDIR"

if (-not (Test-Path $LOG_DIR)) { New-Item -ItemType Directory -Path $LOG_DIR -Force | Out-Null }
Write-Host "  LOG_DIR         = $LOG_DIR"
Write-Host ""

Set-Location $APPDIR

# === Step 0.5: Code Quality Scan ===
Write-Host "[Step 0.5] Running code quality scan..." -ForegroundColor Yellow
$qualityResult = & python scripts/quality-scan.py 2>&1
$qualityExit = $LASTEXITCODE
foreach ($line in $qualityResult) { Write-Host "  $line" }
if ($qualityExit -ne 0) {
  Write-Host "  [WARN] Code quality scan found issues (non-blocking)" -ForegroundColor Yellow
} else {
  Write-Host "  [OK] Code quality scan passed" -ForegroundColor Green
}
Write-Host ""

# ============================================================================
# === Step 1: Build ===
# ============================================================================
Write-Host "[Step 1] Starting build..." -ForegroundColor Yellow
$buildStartTime = Get-Date

switch ($Mode) {
  "hap" {
    Write-Host "  Task: assembleHap (module=entry@default, product=default, debug)"
    $buildOutput = & $HVIGORW assembleHap --mode module -p module=entry@default -p product=default -p buildMode=debug --no-daemon 2>&1
  }
  "app" {
    Write-Host "  Task: assembleApp (product=default, release)"
    $buildOutput = & $HVIGORW assembleApp --mode project -p product=default -p buildMode=release --no-daemon 2>&1
  }
  "test" {
    Write-Host "  Task: assembleHap (module=entry@ohosTest, product=default, debug)"
    $buildOutput = & $HVIGORW assembleHap --mode module -p module=entry@ohosTest -p product=default -p buildMode=debug --no-daemon 2>&1
  }
}

$buildExit = $LASTEXITCODE
$buildOutput | Out-File -FilePath $BUILD_LOG -Encoding utf8
$buildDuration = ((Get-Date) - $buildStartTime).TotalSeconds
Write-Host "  Build duration: $([math]::Round($buildDuration, 1))s"

# ============================================================================
# === Step 1.5: Scan for compilation errors (even if exit code is 0) ===
# ============================================================================
$hasError = $false
foreach ($line in $buildOutput) {
  if ($line -match 'ERROR.*ArkTS Compiler' -or $line -match 'Error Message:' -or $line -match 'BUILD FAILED') {
    $hasError = $true
    Write-Host "  [ERROR] $line" -ForegroundColor Red
  }
}
if ($hasError -and $buildExit -eq 0) {
  Write-Host ""
  Write-Host "  [FAIL] Build exit code is 0 but errors detected!" -ForegroundColor Red
  Write-Host "  Full log: $BUILD_LOG" -ForegroundColor Yellow
  exit 1
}

# ============================================================================
# === Step 2: Check result ===
# ============================================================================
if ($buildExit -ne 0) {
  Write-Host ""
  Write-Host "  [FAIL] Build failed (exit=$buildExit)" -ForegroundColor Red
  Write-Host ""
  Write-Host "=== Full Build Output ===" -ForegroundColor Red
  $buildOutput | ForEach-Object { Write-Host $_ }
  Write-Host ""
  Write-Host "Full log: $BUILD_LOG" -ForegroundColor Yellow
  Write-Host ""
  Write-Host "================================================================" -ForegroundColor Red
  Write-Host "  BUILD FAILED" -ForegroundColor Red
  Write-Host "================================================================" -ForegroundColor Red
  exit 1
}

# Determine artifact path
$artifactPath = ""
$artifactLabel = ""
switch ($Mode) {
  "hap"  { $artifactPath = $MAIN_HAP;    $artifactLabel = "Main HAP" }
  "app"  { $artifactPath = $RELEASE_APP; $artifactLabel = "Release APP" }
  "test" { $artifactPath = $TEST_HAP;    $artifactLabel = "Test HAP" }
}

if (-not (Test-Path $artifactPath)) {
  Write-Host ""
  Write-Host "  [FAIL] Artifact not found: $artifactPath" -ForegroundColor Red
  Write-Host "  Build exited 0 but expected output is missing." -ForegroundColor Red
  Write-Host ""
  Write-Host "Full log: $BUILD_LOG" -ForegroundColor Yellow
  exit 1
}

$artifactSize = [math]::Round((Get-Item $artifactPath).Length / 1KB, 1)
Write-Host ""
Write-Host "  [OK] Build succeeded!" -ForegroundColor Green
Write-Host "  Artifact: $artifactLabel" -ForegroundColor Green
Write-Host "  Path:     $artifactPath" -ForegroundColor Green
Write-Host "  Size:     ${artifactSize}KB" -ForegroundColor Green
Write-Host ""
Write-Host "  Log: $BUILD_LOG" -ForegroundColor Yellow
Write-Host ""
Write-Host "================================================================" -ForegroundColor Green
Write-Host "  BUILD SUCCESS" -ForegroundColor Green
Write-Host "================================================================" -ForegroundColor Green
exit 0

# === 强制提醒: 编译成功后必须安装到模拟器验证 ===
Write-Host "`n[REMINDER] 编译成功！请运行 install.ps1 -Device emulator 安装到模拟器验证。" -ForegroundColor Cyan
Write-Host "[REMINDER] 不要让用户验真机，除非模拟器无法验证。" -ForegroundColor Cyan
