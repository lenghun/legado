# device-ut.ps1 — 设备 UT 门禁（带模拟器重启重试）
# 背景：DevEco 模拟器冷启动后 1–2 分钟 hdc 会掉（进程在、tconn 失败）。
# 本脚本把「重启实例 → 等就绪 → run-all-tests -SkipBuild」做成可重试的一步，
# 避免把环境掉线记成测试失败；真机可用 -Address <ip:port> 跳过重启逻辑。
param(
  [string]$Address = "127.0.0.1:10001",
  [int]$Retries = 2,
  [switch]$RestartEmulator
)

$ErrorActionPreference = "Continue"
$HDC = "E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
$EMU = "E:\soft\DevEco Studio\tools\emulator\Emulator.exe"
$INSTANCE = "Pura 90"
$APPDIR = "E:\workspace\read-listen"

function Test-Device {
  & $HDC tconn $Address *> $null
  Start-Sleep -Seconds 2
  $out = & $HDC -t $Address shell "echo ready" 2>&1
  return (($out -join "`n") -match "ready")
}

function Restart-Emulator {
  Write-Host "  [retry] restarting emulator $INSTANCE ..." -ForegroundColor Yellow
  Get-Process Emulator -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 6
  Start-Process -FilePath $EMU -ArgumentList '-start', $INSTANCE -WindowStyle Minimized | Out-Null
  for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Seconds 3
    if (Test-Device) {
      & $HDC -t $Address shell "power-shell wakeup; uitest uiInput swipe 660 2600 660 500 250" *> $null
      Write-Host "  [retry] emulator ready after $($i * 3 + 6)s" -ForegroundColor Green
      return $true
    }
  }
  return $false
}

$isEmulator = $Address -like "127.0.0.1:*"
for ($attempt = 1; $attempt -le $Retries; $attempt++) {
  Write-Host ""
  Write-Host "[device-ut] attempt $attempt/$Retries ($Address)" -ForegroundColor Cyan

  if ($isEmulator -and ($RestartEmulator -or -not (Get-Process Emulator -ErrorAction SilentlyContinue))) {
    if (-not (Restart-Emulator)) { continue }
  }
  if (-not (Test-Device)) {
    if ($isEmulator -and -not (Restart-Emulator)) { continue }
    if (-not (Test-Device)) { continue }
  }

  & "$APPDIR\run-all-tests.ps1" -DeviceId $Address -SkipBuild
  if ($LASTEXITCODE -eq 0) {
    Write-Host "[device-ut] PASS" -ForegroundColor Green
    exit 0
  }
  Write-Host "[device-ut] attempt $attempt failed; will retry" -ForegroundColor Yellow
}

Write-Host "[device-ut] FAIL after $Retries attempts (device/emulator or tests)" -ForegroundColor Red
exit 1
