# SOURCE-P2-05-R4：真机构造探针 BUSY 场景
# 目的：探针后台跑 48 站期间，前台反复发起聚合搜索（9 s 预算 + Java 10 s 预算），
#       让若干站点的 siteKey 在探针到达时仍处于 abandoned 占用，从而触发一段 status=BUSY。
# 说明：本脚本只读日志、只点 UI，不改配置、不触发夸克授权。
$adb = "D:\dev\android-sdk\platform-tools\adb.exe"
$ev  = "D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod\docs\evidence\source_p2_05_r4"
$log = Join-Path $ev "probe_busy_attempt.log"

# UI 坐标（竖屏 1856x2160）
$DOCK_SEARCH = @(1730, 1710)
$CHIP_ZOUMA  = @(500, 590)
$CHIP_BLACK  = @(230, 590)
$CLEAR_X     = 1725
$CLEAR_Y     = 288

function Dump($tag) {
  $chunk = & $adb logcat -d -s M3CatVod:V flutter:V 2>$null
  Add-Content -Encoding utf8 $log ("### " + $tag + " " + (Get-Date -Format 'HH:mm:ss'))
  Add-Content -Encoding utf8 $log ($chunk -join "`n")
  return $chunk
}

"# SOURCE-P2-05-R4 探针 BUSY 构造尝试 $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" | Set-Content -Encoding utf8 $log

& $adb shell am force-stop com.m3catvod | Out-Null
& $adb shell logcat -c
& $adb shell am start -n com.m3catvod/.MainActivity | Out-Null
Start-Sleep -Seconds 12

# 进入搜索页
& $adb shell input tap $DOCK_SEARCH[0] $DOCK_SEARCH[1] | Out-Null
Start-Sleep -Seconds 3

for ($i = 1; $i -le 8; $i++) {
  $chip = if ($i % 2 -eq 0) { $CHIP_ZOUMA } else { $CHIP_BLACK }
  & $adb shell input tap $chip[0] $chip[1] | Out-Null
  Start-Sleep -Seconds 11
  $null = Dump ("cycle " + $i)
  # 回到 chips：清空输入
  & $adb shell input tap $CLEAR_X $CLEAR_Y | Out-Null
  Start-Sleep -Seconds 2
}

Start-Sleep -Seconds 30
$chunk = Dump "final"
$busy = ($chunk | Select-String -Pattern 'status":"BUSY"')
"### BUSY count = " + $busy.Count | Add-Content -Encoding utf8 $log
($chunk | Select-String -Pattern 'PROBE_SUMMARY') | ForEach-Object { ($_.Line -replace '^.*?:\s','') }
"BUSY records: " + $busy.Count
$busy | ForEach-Object { ($_.Line -replace '^.*?:\s','').Substring(0, 170) } | Select-Object -First 10
