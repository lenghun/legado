param(
  [string]$Address = '127.0.0.1:5555',
  [string]$Bundle = 'com.opensource.audiobook',
  [string]$OutDir = 'test-reports\device-acceptance'
)

# 设备恢复后的一键验收脚本。当前未在设备上执行过；不要把它当成已验收证据。
$ErrorActionPreference = 'Stop'
$HDC = 'E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
$HAP = 'entry\build\default\outputs\default\entry-default-signed.hap'
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

function Shot([string]$name) {
  & $HDC shell 'uitest screenCap' 2>&1 | Out-Null
  & $HDC file recv '/data/local/tmp/screenCap.png' (Join-Path $OutDir "$name.png") 2>&1 | Out-Null
}

function Log([string]$text) {
  $text | Tee-Object -FilePath (Join-Path $OutDir 'acceptance.log') -Append
}

Log "address=$Address time=$(Get-Date -Format o)"
& $HDC tconn $Address

# build.ps1 已负责 ohpm install --all 与签名；这里只安装产物
& $HDC file send $HAP '/data/local/tmp/entry-default-signed.hap'
& $HDC shell 'bm install -r -p /data/local/tmp/entry-default-signed.hap'
& $HDC shell "aa start -b $Bundle -a EntryAbility"
Start-Sleep -Seconds 3
Shot '01-bookshelf'

# 书源页与操作区（控件坐标可能随机型变化，必要时改用 dumpLayout 定位）
& $HDC shell 'uitest uiInput click 900 180' 2>&1 | Out-Null
Start-Sleep -Seconds 1
Shot '02-source-page'
& $HDC shell 'uitest uiInput click 1020 180' 2>&1 | Out-Null
Start-Sleep -Seconds 1
Shot '03-source-more-actions'

# 阅读页：点第一本书（如书架为空则此步需要人工导入/搜索）
& $HDC shell 'uitest uiInput click 200 400' 2>&1 | Out-Null
Start-Sleep -Seconds 2
Shot '04-reader'

# 听书：显示控制栏 → 播放 → 暂停/恢复；退后台再回前台
& $HDC shell 'uitest uiInput click 500 1200' 2>&1 | Out-Null
& $HDC shell 'uitest uiInput click 540 1900' 2>&1 | Out-Null
Start-Sleep -Seconds 10
Shot '05-listening'
& $HDC shell 'uitest uiInput click 540 1900' 2>&1 | Out-Null
Shot '06-paused'
& $HDC shell 'uitest uiInput keyEvent HOME' 2>&1 | Out-Null
Start-Sleep -Seconds 2
& $HDC shell "aa start -b $Bundle -a EntryAbility"
Start-Sleep -Seconds 2
Shot '07-foreground'

$pid = (& $HDC shell "pidof $Bundle").Trim()
Log "pid=$pid"
if ($pid) {
  & $HDC shell "hidumper --mem $pid" | Tee-Object -FilePath (Join-Path $OutDir 'memory.txt') -Append
}
& $HDC shell 'hilog -x 2>/dev/null | grep -E "9902|9901" | tail -200' | Tee-Object -FilePath (Join-Path $OutDir 'hilog.txt') -Append
Log "done. 截图/内存/日志目录：$OutDir"
