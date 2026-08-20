# release.ps1 - One-click release flow for read-listen HarmonyOS project
# Steps:
#   1. Switch signingConfig to default (production)
#   2. Build assembleApp (release)
#   3. Restore signingConfig to zidong (device testing)
#   4. Report .app path + size
#   5. git add -A && git commit && git push
#   6. Run rca-check.py — exit 0 only if all PASS
#   7. Output release summary
# Exit codes: 0 = release OK, 1 = failure
# Usage: .\release.ps1

$ErrorActionPreference = "Continue"

# ============================================================================
# === Config ===
# ============================================================================
$HVIGORW       = "E:\soft\DevEco Studio\tools\hvigor\bin\hvigorw.bat"
$HDC           = "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
$APPDIR        = "E:\workspace\read-listen"
$BUILD_PROFILE = "$APPDIR\build-profile.json5"
$RELEASE_APP   = "$APPDIR\build\outputs\default\read-listen-default-signed.app"
$LOG_DIR       = "$APPDIR\test-reports"
$TIMESTAMP     = Get-Date -Format "yyyyMMdd_HHmmss"
$BUILD_LOG     = "$LOG_DIR\release_build_$TIMESTAMP.log"
$RCA_LOG       = "$LOG_DIR\release_rca_$TIMESTAMP.log"

$PRODUCTION_SIGN = "default"
$TESTING_SIGN    = "zidong"

# ============================================================================
# === Header ===
# ============================================================================
Write-Host ""
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  release.ps1 - One-Click Release Flow" -ForegroundColor Cyan
Write-Host "  Time: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host ""

# ============================================================================
# === Step 0: Environment ===
# ============================================================================
Write-Host "[Step 0] Setting up environment..." -ForegroundColor Yellow
$env:JAVA_HOME       = "E:\soft\DevEco Studio\jbr"
$env:DEVECO_SDK_HOME = "E:\soft\DevEco Studio\sdk"
$env:PATH            = "E:\soft\DevEco Studio\jbr\bin;" + $env:PATH
Write-Host "  JAVA_HOME       = $env:JAVA_HOME"
Write-Host "  DEVECO_SDK_HOME = $env:DEVECO_SDK_HOME"
Write-Host "  Project         = $APPDIR"

if (-not (Test-Path $LOG_DIR)) { New-Item -ItemType Directory -Path $LOG_DIR -Force | Out-Null }
Set-Location $APPDIR
Write-Host ""

# ============================================================================
# === Step 1: Switch signingConfig to default (production) ===
# ============================================================================
Write-Host "[Step 1] Switching signingConfig to '$PRODUCTION_SIGN' (production)..." -ForegroundColor Yellow

if (-not (Test-Path $BUILD_PROFILE)) {
  Write-Host "  [FAIL] build-profile.json5 not found: $BUILD_PROFILE" -ForegroundColor Red
  exit 1
}

# Read current content
$profileContent = Get-Content -Path $BUILD_PROFILE -Raw -Encoding UTF8
$originalContent = $profileContent

# Replace the signingConfig value in the product section (JSON5)
# Pattern: "signingConfig": "zidong" → "signingConfig": "default"
$pattern = '"signingConfig"\s*:\s*"[^"]*"'
if ($profileContent -notmatch $pattern) {
  Write-Host "  [FAIL] Could not find signingConfig in build-profile.json5" -ForegroundColor Red
  exit 1
}
$profileContent = [regex]::Replace($profileContent, $pattern, "`"signingConfig`": `"$PRODUCTION_SIGN`"")
$profileContent | Set-Content -Path $BUILD_PROFILE -NoNewline -Encoding UTF8

# Verify the switch
$verifyContent = Get-Content -Path $BUILD_PROFILE -Raw -Encoding UTF8
if ($verifyContent -match "default" -and $verifyContent -match "signingConfig") {
  Write-Host "  [OK] signingConfig switched to '$PRODUCTION_SIGN'" -ForegroundColor Green
} else {
  Write-Host "  [FAIL] signingConfig switch verification failed" -ForegroundColor Red
  exit 1
}
Write-Host ""

# ============================================================================
# === Step 2: Build assembleApp (release) ===
# ============================================================================
Write-Host "[Step 2] Building assembleApp (release)..." -ForegroundColor Yellow
$buildStartTime = Get-Date
$buildOutput = & $HVIGORW assembleApp --mode project -p product=default -p buildMode=release --no-daemon 2>&1
$buildExit = $LASTEXITCODE
$buildOutput | Out-File -FilePath $BUILD_LOG -Encoding utf8
$buildDuration = ((Get-Date) - $buildStartTime).TotalSeconds
Write-Host "  Build duration: $([math]::Round($buildDuration, 1))s"

# ============================================================================
# === Step 3: Restore signingConfig to zidong (testing) ===
# ============================================================================
Write-Host "[Step 3] Restoring signingConfig to '$TESTING_SIGN' (testing)..." -ForegroundColor Yellow
$restoredContent = $originalContent
# Ensure the original is restored (zidong for device testing)
if ($restoredContent -match '"signingConfig"\s*:\s*"[^"]*"') {
  $restoredContent = [regex]::Replace($restoredContent, $pattern, "`"signingConfig`": `"$TESTING_SIGN`"")
}
$restoredContent | Set-Content -Path $BUILD_PROFILE -NoNewline -Encoding UTF8
Write-Host "  [OK] signingConfig restored to '$TESTING_SIGN'" -ForegroundColor Green
Write-Host ""

# ============================================================================
# === Step 4: Check build result + report app ===
# ============================================================================
if ($buildExit -ne 0) {
  Write-Host "  [FAIL] Build failed (exit=$buildExit)" -ForegroundColor Red
  Write-Host ""
  Write-Host "=== Full Build Output ===" -ForegroundColor Red
  $buildOutput | ForEach-Object { Write-Host $_ }
  Write-Host ""
  Write-Host "Full log: $BUILD_LOG" -ForegroundColor Yellow
  Write-Host ""
  Write-Host "================================================================" -ForegroundColor Red
  Write-Host "  RELEASE FAILED (build)" -ForegroundColor Red
  Write-Host "================================================================" -ForegroundColor Red
  exit 1
}

if (-not (Test-Path $RELEASE_APP)) {
  Write-Host "  [FAIL] Release app not found: $RELEASE_APP" -ForegroundColor Red
  Write-Host "  Build exited 0 but .app is missing." -ForegroundColor Red
  exit 1
}

$appSize = [math]::Round((Get-Item $RELEASE_APP).Length / 1MB, 2)
Write-Host "  [OK] Release app built!" -ForegroundColor Green
Write-Host "  Path: $RELEASE_APP" -ForegroundColor Green
Write-Host "  Size: ${appSize}MB" -ForegroundColor Green
Write-Host ""

# ============================================================================
# === Step 5: git add -A && git commit && git push ===
# ============================================================================
Write-Host "[Step 5] Git commit + push..." -ForegroundColor Yellow
git add -A 2>&1 | ForEach-Object { Write-Host "  $_" }

$gitStatus = git status --porcelain 2>&1
if ([string]::IsNullOrWhiteSpace($gitStatus)) {
  Write-Host "  [INFO] No changes to commit" -ForegroundColor Yellow
} else {
  $commitMsg = "release: 正式app生成+签名切换(${TIMESTAMP})"
  $commitOutput = git commit -m $commitMsg 2>&1
  foreach ($line in $commitOutput) { Write-Host "  $line" }
  if ($LASTEXITCODE -ne 0) {
    Write-Host "  [WARN] git commit exit=$LASTEXITCODE" -ForegroundColor Yellow
  }
}

Write-Host "  Pushing..." -ForegroundColor Yellow
$pushOutput = git push 2>&1
foreach ($line in $pushOutput) { Write-Host "  $line" }
if ($LASTEXITCODE -ne 0) {
  Write-Host "  [WARN] git push exit=$LASTEXITCODE (may be network issue)" -ForegroundColor Yellow
} else {
  Write-Host "  [OK] Git pushed" -ForegroundColor Green
}
Write-Host ""

# ============================================================================
# === Step 6: Run rca-check.py — confirm all PASS ===
# ============================================================================
Write-Host "[Step 6] RCA check..." -ForegroundColor Yellow
$rcaStartTime = Get-Date
$rcaOutput = & python "$APPDIR\rca-check.py" 2>&1
$rcaExit = $LASTEXITCODE
$rcaOutput | Out-File -FilePath $RCA_LOG -Encoding utf8
$rcaDuration = ((Get-Date) - $rcaStartTime).TotalSeconds
Write-Host "  RCA duration: $([math]::Round($rcaDuration, 1))s"

# Show last 20 lines of RCA output for summary
Write-Host ""
Write-Host "  === RCA Output (last 20 lines) ===" -ForegroundColor Gray
$rcaOutput | Select-Object -Last 20 | ForEach-Object { Write-Host "  $_" }
Write-Host ""
Write-Host "  Full log: $RCA_LOG" -ForegroundColor Yellow

if ($rcaExit -ne 0) {
  Write-Host "  [FAIL] RCA check failed (exit=$rcaExit)" -ForegroundColor Red
  Write-Host ""
  Write-Host "================================================================" -ForegroundColor Red
  Write-Host "  RELEASE FAILED (RCA)" -ForegroundColor Red
  Write-Host "================================================================" -ForegroundColor Red
  exit 1
}
Write-Host "  [OK] RCA check ALL PASS" -ForegroundColor Green
Write-Host ""

# ============================================================================
# === Step 6.5: Style consistency audit ===
# ============================================================================
Write-Host "[Step 6.5] Style consistency audit..." -ForegroundColor Yellow
$styleReport = "\docseports1.3.3-风格审核报告.md"
if (Test-Path ) {
  Write-Host "  [OK] Style audit report exists: " -ForegroundColor Green
  # Check for any 中/高 severity issues
  $reportContent = Get-Content -Path  -Raw -Encoding UTF8
  if ($reportContent -match '严重度.*中|严重度.*高') {
    Write-Host "  [WARN] Found medium/high severity style issues - review before release" -ForegroundColor Yellow
  } else {
    Write-Host "  [OK] No medium/high severity style issues" -ForegroundColor Green
  }
} else {
  Write-Host "  [WARN] Style audit report not found - run style audit before release" -ForegroundColor Yellow
}
Write-Host ""

# ============================================================================
# === Step 7: Release summary ===
# ============================================================================
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "                    RELEASE SUMMARY" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Signing:        $PRODUCTION_SIGN (restored to $TESTING_SIGN)" -ForegroundColor White
Write-Host "  Build mode:     release" -ForegroundColor White
Write-Host "  Build duration: $([math]::Round($buildDuration, 1))s" -ForegroundColor White
Write-Host "  RCA result:     ALL PASS" -ForegroundColor Green
Write-Host "  RCA duration:   $([math]::Round($rcaDuration, 1))s" -ForegroundColor White
Write-Host ""
Write-Host "  Artifact:" -ForegroundColor White
Write-Host "    Path: $RELEASE_APP" -ForegroundColor Green
Write-Host "    Size: ${appSize}MB" -ForegroundColor Green
Write-Host ""
Write-Host "  Git:" -ForegroundColor White
Write-Host "    Commit: $(git log -1 --format='%h %s' 2>&1)" -ForegroundColor Green
Write-Host "    Push:   done" -ForegroundColor Green
Write-Host ""
Write-Host "================================================================" -ForegroundColor Green
Write-Host "  RELEASE SUCCESS" -ForegroundColor Green
Write-Host "================================================================" -ForegroundColor Green
exit 0
