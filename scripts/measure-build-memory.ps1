$ErrorActionPreference = 'Stop'
$root = 'E:\workspace\read-listen'
$out = Join-Path $root '.ai-notes\build-memory.json'
$started = Get-Date
$job = Start-Job -ScriptBlock {
  Set-Location 'E:\workspace\read-listen'
  & .\build.ps1 -Mode hap
}
$peakJava = 0L
$peakNode = 0L
$peakAll = 0L
$processNames = @{}
$samples = 0
while ($job.State -eq 'Running') {
  $java = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'java|jbr' })
  $node = @(Get-Process node -ErrorAction SilentlyContinue)
  foreach ($p in @($java + $node)) { $processNames[$p.ProcessName] = $true }
  $j = ($java | Measure-Object WorkingSet64 -Sum).Sum
  $n = ($node | Measure-Object WorkingSet64 -Sum).Sum
  if ($j -gt $peakJava) { $peakJava = $j }
  if ($n -gt $peakNode) { $peakNode = $n }
  if (($j + $n) -gt $peakAll) { $peakAll = $j + $n }
  $samples++
  Start-Sleep -Milliseconds 100
}
$log = Receive-Job $job
$ended = Get-Date
$hap = Get-Item 'E:\workspace\read-listen\entry\build\default\outputs\default\entry-default-signed.hap' -ErrorAction SilentlyContinue
$result = [ordered]@{
  started = $started.ToString('o')
  ended = $ended.ToString('o')
  durationSec = [math]::Round(($ended - $started).TotalSeconds, 1)
  samples = $samples
  peakJavaMB = [math]::Round($peakJava / 1MB, 1)
  peakNodeMB = [math]::Round($peakNode / 1MB, 1)
  peakJavaPlusNodeMB = [math]::Round($peakAll / 1MB, 1)
  hapBytes = if ($hap) { $hap.Length } else { 0 }
  processNames = @($processNames.Keys)
  note = '100ms 轮询 Get-Process java/node 的 WorkingSet64 求和；是构建期进程内存，不是运行时 App 内存'
}
$result | ConvertTo-Json | Set-Content -Encoding UTF8 $out
$log | Select-Object -Last 12
$result | ConvertTo-Json
