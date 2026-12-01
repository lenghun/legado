param(
  [string]$Address = '127.0.0.1:10001',
  [string]$Bundle = 'com.opensource.audiobook',
  [string]$OutDir = 'test-reports\device-acceptance',
  [switch]$SkipInstall
)

# 设备（真机/DevEco 模拟器）上的自动验收：
#   - 全程用 dumpLayout 定位控件，不写死像素坐标，手机/模拟器分辨率都能跑
#   - 截图统一 .jpeg（部分设备 screenCap 拒绝 .png）
#   - 空书架只跑壳层 smoke（书架/书源/设置），有书才继续阅读与听书；跳过的步骤明确记录
#   - 任一步失败退出码 1，证据留在 $OutDir/emu_<时间戳>/
$ErrorActionPreference = 'Stop'
$HDC = 'E:\soft\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe'
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$RunDir = Join-Path $OutDir "emu_$stamp"
New-Item -ItemType Directory -Force -Path $RunDir | Out-Null
$Results = New-Object System.Collections.Generic.List[string]

function Log([string]$text) {
  $line = "$(Get-Date -Format 'HH:mm:ss') $text"
  Write-Host $line
  $line | Out-File -FilePath (Join-Path $RunDir 'acceptance.log') -Append -Encoding utf8
}

function Hdc([string]$cmd) {
  return (& $HDC -t $Address shell $cmd 2>&1)
}

function Dump([string]$name) {
  $remote = "/data/local/tmp/acc_$name.json"
  & $HDC -t $Address shell "uitest dumpLayout -p $remote" 2>&1 | Out-Null
  $local = Join-Path $RunDir "$name.json"
  & $HDC -t $Address file recv $remote $local 2>&1 | Out-Null
  if (-not (Test-Path $local)) { throw "dumpLayout 未产出 $name" }
  return (Get-Content $local -Raw -Encoding utf8 | ConvertFrom-Json)
}

function Shot([string]$name) {
  $remote = "/data/local/tmp/acc_$name.jpeg"
  & $HDC -t $Address shell "uitest screenCap -p $remote" 2>&1 | Out-Null
  & $HDC -t $Address file recv $remote (Join-Path $RunDir "$name.jpeg") 2>&1 | Out-Null
}

function AllNodes($node) {
  $acc = @()
  if ($node.attributes) { $acc += $node.attributes }
  foreach ($child in @($node.children)) {
    if ($null -ne $child) { $acc += AllNodes $child }
  }
  return $acc
}

function Find-Node($json, [string]$pattern, [string]$typeLike = '', [int]$minY = -1) {
  $rx = [regex]$pattern
  foreach ($a in (AllNodes $json)) {
    $t = [string]$a.text
    if (-not $t) { continue }
    if (-not $rx.IsMatch($t)) { continue }
    if ($typeLike -and ([string]$a.type) -notmatch $typeLike) { continue }
    $b = [string]$a.bounds
    $m = [regex]::Match($b, '\[(\d+),(\d+)\]\[(\d+),(\d+)\]')
    if (-not $m.Success) { continue }
    $y1 = [int]$m.Groups[2].Value
    if ($minY -ge 0 -and $y1 -lt $minY) { continue }
    return @{ text = $t; x = ([int]$m.Groups[1].Value + [int]$m.Groups[3].Value) / 2; y = $y1 }
  }
  return $null
}

function Click-Node($node) {
  if (-not $node) { throw '控件未找到，无法点击' }
  & $HDC -t $Address shell "uitest uiInput click $([int]$node.x) $([int]$node.y)" 2>&1 | Out-Null
}

function Show-ReaderControls {
  Hdc 'uitest uiInput click 540 1200' | Out-Null
  Start-Sleep -Milliseconds 700
}

function Wait-Text([string]$pattern, [int]$seconds = 12) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    try {
      $d = Dump 'wait'
      $n = Find-Node $d $pattern
      if ($n) { return $d }
    } catch { }
    Start-Sleep -Milliseconds 700
  }
  return $null
}

function Step([string]$name, [scriptblock]$body) {
  Log "STEP $name"
  try {
    & $body
    $Results.Add("PASS  $name")
    Log "PASS  $name"
  } catch {
    $Results.Add("FAIL  $name :: $($_.Exception.Message)")
    Log "FAIL  $name :: $($_.Exception.Message)"
    Shot "fail-$name"
    throw
  }
}

$ExitCode = 0
try {
  Log "address=$Address bundle=$Bundle dir=$RunDir"
  & $HDC tconn $Address 2>&1 | ForEach-Object { Log "  $_" }

  if (-not $SkipInstall) {
    Step 'install' {
      $installer = Join-Path $PSScriptRoot '..\install.ps1'
      & $installer -Device phone -Address $Address 2>&1 | ForEach-Object { Log "  $_" }
      if ($LASTEXITCODE -ne 0) { throw "install.ps1 exit=$LASTEXITCODE" }
    }
  } else {
    Log 'SKIP install（-SkipInstall）'
  }

  Step 'launch' {
    Hdc "aa force-stop $Bundle" | Out-Null
    Start-Sleep -Milliseconds 500
    # 模拟器/真机放置一段时间会自动息屏；息屏时 dumpLayout 为空，先常亮、唤醒、上滑解锁
    Hdc 'power-shell setmode 602' | Out-Null
    Hdc 'power-shell wakeup' | Out-Null
    Start-Sleep -Seconds 1
    Hdc 'uitest uiInput swipe 660 2600 660 500 250' | Out-Null
    Start-Sleep -Seconds 1
    $d = $null
    $ok = $false
    # 冷启动/首装后可能先弹授权、也可能 hdc 刚重连导致第一次 aa start 落空；重试几次再判定
    for ($i = 0; $i -lt 4; $i++) {
      Hdc "aa start -a EntryAbility -b $Bundle" | Out-Null
      Start-Sleep -Seconds 3
      for ($j = 0; $j -lt 3; $j++) {
        $d = Dump 'launch'
        $allow = Find-Node $d '^(允许|同意|确定|知道了)$' 'Button|Text'
        if (-not $allow) { break }
        Log "  dismiss prompt: $($allow.text)"
        Click-Node $allow
        Start-Sleep -Seconds 2
      }
      $d = Dump 'launch'
      if (Find-Node $d '书源') { $ok = $true; break }
      Start-Sleep -Seconds 2
    }
    if (-not $ok) { throw '未进入书架页（找不到「书源」入口）' }
    if (-not (Find-Node $d '书架' 'Button|Text' 2000)) { throw '底部缺少「书架」' }
    Shot '01-bookshelf'
  }

  Step 'source-page' {
    $d = Dump 'shelf'
    $tab = Find-Node $d '^书源$' 'Text' 2000
    if (-not $tab) { $tab = Find-Node $d '^书源$' }
    Click-Node $tab
    Start-Sleep -Seconds 2
    $p = Dump 'source'
    if (-not (Find-Node $p '书源')) { throw '书源页未打开' }
    Shot '02-source'
    # 书源是主页面内的 tab，不是路由；按 Back 会直接退出 App，所以点底部「书架」返回
    $backTab = Find-Node (Dump 'source2') '^书架$' 'Text' 2000
    if ($backTab) { Click-Node $backTab } else { Hdc "aa start -a EntryAbility -b $Bundle" | Out-Null }
    Start-Sleep -Seconds 2
  }

  Step 'settings-version' {
    Hdc "aa start -a EntryAbility -b $Bundle" | Out-Null
    Start-Sleep -Seconds 2
    $d = Dump 'shelf2'
    $tab = Find-Node $d '^设置$' 'Text' 2000
    if (-not $tab) { $tab = Find-Node $d '^设置$' }
    Click-Node $tab
    Start-Sleep -Seconds 2
    $s = Dump 'settings'
    $v = Find-Node $s '^\d+\.\d+\.\d+$'
    if (-not $v) { throw '设置页找不到版本号' }
    Log "  version=$($v.text)"
    Shot '03-settings'
    $backTab2 = Find-Node (Dump 'settings2') '^书架$' 'Text' 2000
    if ($backTab2) { Click-Node $backTab2 }
    Start-Sleep -Seconds 1
  }

  $script:hasBook = $false
  Step 'detect-books' {
    $d = Dump 'shelf3'
    $hint = Find-Node $d '^\d+\s*本书'
    if (-not $hint) { throw '书架页缺少「N本书」统计' }
    Log "  $($hint.text)"
    $bookMatch = [regex]::Match([string]$hint.text, '^(\d+)\s*本书')
    $script:hasBook = $bookMatch.Success -and ([int]$bookMatch.Groups[1].Value -gt 0)
    Log "  hasBook=$hasBook"
  }

  if ($hasBook) {
    Step 'reader-open' {
      $d = Dump 'shelf4'
      $pos = Find-Node $d '^读到: '
      if ($pos) {
        $clickY = [int]($pos.y - 60)
        if ($clickY -lt 100) { $clickY = [int]$pos.y }
        & $HDC -t $Address shell "uitest uiInput click $([int]$pos.x) $clickY" 2>&1 | Out-Null
      } else {
        $hint = Find-Node $d '^\d+\s*本书'
        if (-not $hint) { throw '书架页缺少「N本书」统计' }
        $firstBook = Find-Node $d '.+' 'Text' ([int]$hint.y + 20)
        Click-Node $firstBook
      }
      Start-Sleep -Seconds 5
      Show-ReaderControls
      $r = Dump 'reader'
      if (-not (Find-Node $r '\d+/\d+章')) { throw '阅读页缺少「章节/总数」进度' }
      if (-not (Find-Node $r '^目录$')) { throw '阅读页缺少「目录」按钮' }
      Shot '04-reader'
    }

    Step 'tts-start' {
      $r = Dump 'reader2'
      $btn = Find-Node $r '^听书$' 'Button'
      Click-Node $btn
      Start-Sleep -Seconds 6
      Show-ReaderControls
      $r2 = Dump 'tts'
      if (-not (Find-Node $r2 '^暂停$')) { throw '点「听书」后没有出现「暂停」' }
      Shot '05-listening'
    }

    Step 'tts-pause' {
      $r = Dump 'tts2'
      Click-Node (Find-Node $r '^暂停$' 'Button')
      Start-Sleep -Seconds 2
      Show-ReaderControls
      $r2 = Dump 'paused'
      if (-not (Find-Node $r2 '^听书$')) { throw '暂停后没有回到「听书」' }
      Shot '06-paused'
    }

    Step 'background-foreground' {
      Hdc 'uitest uiInput keyEvent HOME' | Out-Null
      Start-Sleep -Seconds 2
      Hdc "aa start -a EntryAbility -b $Bundle" | Out-Null
      Start-Sleep -Seconds 3
      $r = Dump 'foreground'
      if (-not (Find-Node $r '\d+/\d+章')) {
        Show-ReaderControls
        $r = Dump 'foreground'
      }
      if (-not (Find-Node $r '\d+/\d+章')) { throw '回前台后阅读页未恢复' }
      Shot '07-foreground'
    }
  } else {
    Log 'SKIP 阅读/听书：书架为空（需要先导入书或书源）'
    $Results.Add('SKIP  reader/tts（书架为空）')
  }

  $appPid = (Hdc "pidof $Bundle").Trim()
  Log "pid=$appPid"
  if ($appPid) { Hdc "hidumper --mem $appPid" | Out-File (Join-Path $RunDir 'memory.txt') -Encoding utf8 }
  Hdc 'hilog -x 2>/dev/null | grep -E "9901|9902" | tail -200' | Out-File (Join-Path $RunDir 'hilog.txt') -Encoding utf8
} catch {
  $ExitCode = 1
  Log "ABORT: $($_.Exception.Message)"
} finally {
  Hdc 'power-shell setmode 601' | Out-Null
  $summary = $Results -join "`n"
  $summary | Out-File (Join-Path $RunDir 'summary.txt') -Encoding utf8
  Log "==== SUMMARY ===="
  Log $summary
  Log "evidence=$RunDir"
}
exit $ExitCode
