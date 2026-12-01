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
$DEVECO_ROOT  = if ($env:DEVECO_ROOT) { $env:DEVECO_ROOT } else { "E:\soft\DevEco Studio" }
$HVIGORW      = if ($env:HVIGORW) { $env:HVIGORW } else { Join-Path $DEVECO_ROOT "tools\hvigor\bin\hvigorw.bat" }
$OHPM         = if ($env:OHPM) { $env:OHPM } else { Join-Path $DEVECO_ROOT "tools\ohpm\bin\ohpm.bat" }
$HDC          = Join-Path $DEVECO_ROOT "sdk\default\openharmony\toolchains\hdc.exe"
$APPDIR       = $PSScriptRoot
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
$env:JAVA_HOME = Join-Path $DEVECO_ROOT "jbr"
if (-not $env:DEVECO_SDK_HOME) { $env:DEVECO_SDK_HOME = Join-Path $DEVECO_ROOT "sdk" }
$env:PATH = (Join-Path $env:JAVA_HOME "bin") + ";" + $env:PATH
Write-Host "  JAVA_HOME       = $env:JAVA_HOME"
Write-Host "  DEVECO_SDK_HOME = $env:DEVECO_SDK_HOME"
Write-Host "  HVIGORW         = $HVIGORW"
Write-Host "  Project         = $APPDIR"

if (-not (Test-Path $LOG_DIR)) { New-Item -ItemType Directory -Path $LOG_DIR -Force | Out-Null }
Write-Host "  LOG_DIR         = $LOG_DIR"
Write-Host ""

Set-Location $APPDIR

if (-not (Test-Path -LiteralPath $OHPM -PathType Leaf)) {
  Write-Host "  [FAIL] ohpm not found: $OHPM" -ForegroundColor Red
  exit 1
}
if (-not (Test-Path -LiteralPath $HVIGORW -PathType Leaf)) {
  Write-Host "  [FAIL] hvigorw not found: $HVIGORW" -ForegroundColor Red
  exit 1
}

# HAR 模块化后必须先安装本地依赖链接，否则 @audiobook/* 在干净工作区无法解析
Write-Host "[Step 0.5] ohpm install --all (local HAR links)..." -ForegroundColor Yellow
& $OHPM install --all | Out-Host
if ($LASTEXITCODE -ne 0) {
  Write-Host "  [FAIL] ohpm install --all failed (exit=$LASTEXITCODE)" -ForegroundColor Red
  exit 1
}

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
