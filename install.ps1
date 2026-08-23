# install.ps1 - Install HAP to device (uninstall old → install new → launch)
# Devices:
#   -Device emulator (default): 127.0.0.1:5555
#   -Device phone:               6CS9K26108013767
#   -Device all:                 both devices
# Exit codes: 0 = success, 1 = failure
# Usage:
#   .\install.ps1                      # emulator
#   .\install.ps1 -Device phone        # real phone
#   .\install.ps1 -Device all          # both
#
# NOTE: signingConfig is set at build time (build.ps1), this script does NOT modify config.

param(
  [ValidateSet("emulator","phone","all")]
  [string]$Device = "emulator"
)

$ErrorActionPreference = "Continue"

# ============================================================================
# === Config ===
# ============================================================================
$HDC      = "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
$APPDIR   = "E:\workspace\read-listen"
$MAIN_HAP = "$APPDIR\entry\build\default\outputs\default\entry-default-signed.hap"
$BUNDLE   = "com.opensource.audiobook"
$ABILITY  = "EntryAbility"

$EMULATOR = "127.0.0.1:5555"
$PHONE    = "6CS9K26108013767"

# ============================================================================
# === Header ===
# ============================================================================
Write-Host ""
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  install.ps1 - Install to device(s): $Device" -ForegroundColor Cyan
Write-Host "  Time: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host ""

# ============================================================================
# === Check hap exists ===
# ============================================================================
if (-not (Test-Path $MAIN_HAP)) {
  Write-Host "  [FAIL] HAP not found: $MAIN_HAP" -ForegroundColor Red
  Write-Host "  Run .\build.ps1 -Mode hap first." -ForegroundColor Yellow
  exit 1
}

$hapSize = [math]::Round((Get-Item $MAIN_HAP).Length / 1KB, 1)
Write-Host "  HAP: $MAIN_HAP (${hapSize}KB)" -ForegroundColor Green
Write-Host "  Bundle: $BUNDLE" -ForegroundColor Green
Write-Host "  Ability: $ABILITY" -ForegroundColor Green
Write-Host ""

# ============================================================================
# === Determine target devices ===
# ============================================================================
$targets = @()
switch ($Device) {
  "emulator" { $targets = @($EMULATOR) }
  "phone"    { $targets = @($PHONE) }
  "all"      { $targets = @($EMULATOR, $PHONE) }
}

# ============================================================================
# === Helper: Install to single device ===
# ============================================================================
function InstallToDevice {
  param([string]$DeviceId)

  Write-Host "----------------------------------------------------------------" -ForegroundColor Yellow
  Write-Host "  Device: $DeviceId" -ForegroundColor Yellow
  Write-Host "----------------------------------------------------------------" -ForegroundColor Yellow

  # Check device is connected
  $deviceList = & $HDC list targets 2>&1
  $deviceFound = $false
  foreach ($d in $deviceList) {
    if ($d.Trim() -eq $DeviceId) { $deviceFound = $true; break }
  }
  if (-not $deviceFound) {
    Write-Host "  [WARN] Device not connected: $DeviceId — skipping" -ForegroundColor Yellow
    return $false
  }
  Write-Host "  [OK] Device connected" -ForegroundColor Green

  # Stop app if running
  Write-Host "  Stopping app..." -ForegroundColor Yellow
  & $HDC -t $DeviceId shell "aa force-stop $BUNDLE" 2>&1 | Out-Null
  Start-Sleep -Seconds 1

  # Uninstall old version (ignore errors if not installed)
  Write-Host "  Uninstalling old version..." -ForegroundColor Yellow
  $uninstallOutput = & $HDC -t $DeviceId uninstall $BUNDLE 2>&1
  foreach ($line in $uninstallOutput) { Write-Host "    $line" }
  # Don't check exit code — uninstall may fail if not installed

  # Install new hap
  Write-Host "  Installing new HAP..." -ForegroundColor Yellow
  $installOutput = & $HDC -t $DeviceId install $MAIN_HAP 2>&1
  foreach ($line in $installOutput) { Write-Host "    $line" }

  if ($installOutput -match "install\s+(successfully|success)" -or $LASTEXITCODE -eq 0) {
    Write-Host "  [OK] Install succeeded" -ForegroundColor Green
  } else {
    Write-Host "  [FAIL] Install may have failed" -ForegroundColor Red
    return $false
  }

  # Launch app
  Write-Host "  Launching app..." -ForegroundColor Yellow
  $launchCmd = "aa start -a $ABILITY -b $BUNDLE"
  $launchOutput = & $HDC -t $DeviceId shell $launchCmd 2>&1
  foreach ($line in $launchOutput) { Write-Host "    $line" }
  Start-Sleep -Seconds 2

  if ($launchOutput -match "start ability (successfully|success)" -or $LASTEXITCODE -eq 0) {
    Write-Host "  [OK] App launched" -ForegroundColor Green
  } else {
    Write-Host "  [WARN] Launch uncertain, app may still be starting" -ForegroundColor Yellow
  }

  Write-Host "  [OK] Device $DeviceId done" -ForegroundColor Green
  Write-Host ""
  return $true
}

# ============================================================================
# === Install to all target devices ===
# ============================================================================
$allSuccess = $true
$successCount = 0
$failCount = 0

foreach ($target in $targets) {
  $result = InstallToDevice -DeviceId $target
  if ($result) {
    $successCount++
  } else {
    $failCount++
    $allSuccess = $false
  }
}

# ============================================================================
# === Summary ===
# ============================================================================
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  INSTALL SUMMARY" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  Target devices: $($targets.Count)" -ForegroundColor White
Write-Host "  Success:        $successCount" -ForegroundColor Green
Write-Host "  Failed/Skipped: $failCount" -ForegroundColor Red
Write-Host ""

if ($allSuccess -and $successCount -eq $targets.Count) {
  Write-Host "  ALL DEVICES INSTALLED SUCCESSFULLY" -ForegroundColor Green
  Write-Host "================================================================" -ForegroundColor Green
  exit 0
} else {
  Write-Host "  SOME DEVICES FAILED OR SKIPPED" -ForegroundColor Red
  Write-Host "================================================================" -ForegroundColor Red
  exit 1
}
