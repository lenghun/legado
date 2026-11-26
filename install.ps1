# install.ps1 - Install HAP to device with version verification
# Devices:
#   -Device emulator (default): 127.0.0.1:5555
#   -Device phone:               -Address 下传的 ip:port（缺省用下方 $PHONE；手机换网络就会变）
#   -Device all:                 both devices
# Exit codes: 0 = success, 1 = failure
# Usage:
#   .\install.ps1                                  # emulator
#   .\install.ps1 -Device phone -Address 192.168.0.105:41099
#   .\install.ps1 -Device all                      # both

param(
  [ValidateSet("emulator","phone","all","auto")]
  [string]$Device = "emulator",
  # 手机「无线调试」页显示的 ip:port（每次开启都可能变，别再写死在脚本里）
  [string]$Address = ""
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
$PHONE    = "192.168.3.26:34773"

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
# === Pre-flight checks ===
# ============================================================================

# Check 1: HAP file exists
if (-not (Test-Path $MAIN_HAP)) {
  Write-Host "  [FAIL] HAP not found: $MAIN_HAP" -ForegroundColor Red
  Write-Host "  Run .\build.ps1 -Mode hap first." -ForegroundColor Yellow
  exit 1
}

# Check 2: HAP is recently built (within 10 minutes)
$hapTime = (Get-Item $MAIN_HAP).LastWriteTime
$ageMinutes = ((Get-Date) - $hapTime).TotalMinutes
if ($ageMinutes -gt 10) {
  Write-Host "  [WARN] HAP is $([math]::Round($ageMinutes, 1)) minutes old — may be stale!" -ForegroundColor Yellow
  Write-Host "  HAP built at: $($hapTime.ToString('yyyy-MM-dd HH:mm:ss'))" -ForegroundColor Yellow
  Write-Host "  Consider re-running build.ps1 -Mode hap first." -ForegroundColor Yellow
  Write-Host ""
}

# Check 3: Verify HAP contains expected version (by checking app.json5)
$appJson5 = "$APPDIR\AppScope\app.json5"
if (Test-Path $appJson5) {
  $jsonContent = Get-Content $appJson5 -Raw
  $versionMatch = [regex]::Match($jsonContent, '"versionName"\s*:\s*"([^"]+)"')
  if ($versionMatch.Success) {
    $expectedVersion = $versionMatch.Groups[1].Value
    Write-Host "  Expected version: $expectedVersion" -ForegroundColor Green
  }
}

$hapSize = [math]::Round((Get-Item $MAIN_HAP).Length / 1KB, 1)
$hapModified = $hapTime.ToString('yyyy-MM-dd HH:mm:ss')
Write-Host "  HAP: $MAIN_HAP (${hapSize}KB, modified: $hapModified)" -ForegroundColor Green
Write-Host "  Bundle: $BUNDLE" -ForegroundColor Green
Write-Host "  Ability: $ABILITY" -ForegroundColor Green
Write-Host ""

# ============================================================================
# === Determine target devices ===
# ============================================================================
$targets = @()
switch ($Device) {
  "emulator" { $targets = @($EMULATOR) }
  "phone"    { $targets = @(if ($Address) { $Address } else { $PHONE }) }
  "all"      { $targets = @($EMULATOR, $(if ($Address) { $Address } else { $PHONE })) }
  # auto：装到 hdc 当前在线的一切设备（USB 或已 tconn 过的无线），不用记序列号/IP
  "auto" {
    $found = @()
    foreach ($raw in (& $HDC list targets 2>&1)) {
      $s = "$raw".Trim()
      if (-not $s) { continue }
      if ($s -match '^\[') { continue }          # [Empty]
      if ($s -match 'Offline') { continue }      # 只挑在线的
      $found += ($s -split '\s+')[0]
    }
    if ($found.Count -eq 0) {
      Write-Host "  [FAIL] -Device auto 没找到在线设备。" -ForegroundColor Red
      Write-Host "  手机：设置 → 系统和更新 → 开发人员选项 → 无线调试，把页面上的 ip:端口 用 -Address 传入；" -ForegroundColor Yellow
      Write-Host "        或插 USB 线（USB 调试已开）后重跑。" -ForegroundColor Yellow
      exit 1
    }
    $targets = $found
  }
}

# ============================================================================
# === Helper: Install to single device ===
# ============================================================================
function InstallToDevice {
  param([string]$DeviceId)

  Write-Host "----------------------------------------------------------------" -ForegroundColor Yellow
  Write-Host "  Device: $DeviceId" -ForegroundColor Yellow
  Write-Host "----------------------------------------------------------------" -ForegroundColor Yellow

  # Connect device (for wireless)
  if ($DeviceId -match "^\d+\.\d+\.\d+\.\d+:\d+$") {
    & $HDC tconn $DeviceId 2>&1 | Out-Null
    Start-Sleep -Seconds 1
  }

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

  # Install with -r (replace, keep data)
  Write-Host "  Installing (replace, keep data)..." -ForegroundColor Yellow
  $installOutput = & $HDC -t $DeviceId install -r $MAIN_HAP 2>&1

  $installSuccess = $false
  foreach ($line in $installOutput) {
    Write-Host "    $line" -ForegroundColor Gray
    if ($line -match "install.*successfully" -or $line -match "install.*success") {
      $installSuccess = $true
    }
  }

  if (-not $installSuccess) {
    # Fallback: uninstall -k (keep data) + install
    Write-Host "  [WARN] install -r failed, trying uninstall -k + install..." -ForegroundColor Yellow
    & $HDC -t $DeviceId shell "bm uninstall -n $BUNDLE -k" 2>&1 | Out-Null
    Start-Sleep -Seconds 2
    $installOutput2 = & $HDC -t $DeviceId install $MAIN_HAP 2>&1
    foreach ($line in $installOutput2) {
      Write-Host "    $line" -ForegroundColor Gray
      if ($line -match "install.*successfully" -or $line -match "install.*success") {
        $installSuccess = $true
      }
    }
  }

  if (-not $installSuccess) {
    Write-Host "  [FAIL] Install failed" -ForegroundColor Red
    return $false
  }
  Write-Host "  [OK] Install succeeded" -ForegroundColor Green

  # Verify installed version matches expected
  Write-Host "  Verifying installed version..." -ForegroundColor Yellow
  Start-Sleep -Seconds 1
  $bmOutput = & $HDC -t $DeviceId shell "bm dump -n $BUNDLE" 2>&1
  $installedVersion = ""
  foreach ($line in $bmOutput) {
    $vMatch = [regex]::Match($line, '"versionName"\s*:\s*"([^"]*)"')
    # bm dump 里有多处 versionName（appQuickFix 等是空串），必须跳过空值再比对
    if ($vMatch.Success -and $vMatch.Groups[1].Value) {
      $installedVersion = $vMatch.Groups[1].Value
      break
    }
  }

  if ($installedVersion -and $expectedVersion) {
    if ($installedVersion -eq $expectedVersion) {
      Write-Host "  [OK] Version verified: $installedVersion" -ForegroundColor Green
    } else {
      Write-Host "  [FAIL] Version mismatch! Expected: $expectedVersion, Installed: $installedVersion" -ForegroundColor Red
      Write-Host "  HAP may be stale — re-run build.ps1 -Mode hap" -ForegroundColor Red
      return $false
    }
  } else {
    Write-Host "  [WARN] Could not verify version (expected: $expectedVersion, installed: $installedVersion)" -ForegroundColor Yellow
  }

  # Launch app
  Write-Host "  Launching app..." -ForegroundColor Yellow
  $launchCmd = "aa start -a $ABILITY -b $BUNDLE"
  $launchOutput = & $HDC -t $DeviceId shell $launchCmd 2>&1
  foreach ($line in $launchOutput) { Write-Host "    $line" -ForegroundColor Gray }
  Start-Sleep -Seconds 2

  if ($launchOutput -match "start ability.*success") {
    Write-Host "  [OK] App launched" -ForegroundColor Green
  } else {
    Write-Host "  [WARN] Launch uncertain" -ForegroundColor Yellow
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
  Write-Host "  Version: $expectedVersion" -ForegroundColor Green
  Write-Host "================================================================" -ForegroundColor Green
  exit 0
} else {
  Write-Host "  SOME DEVICES FAILED OR SKIPPED" -ForegroundColor Red
  Write-Host "================================================================" -ForegroundColor Red
  exit 1
}
