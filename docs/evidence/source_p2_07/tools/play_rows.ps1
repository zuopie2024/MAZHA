# SOURCE-P2-07: drive aggregate search + per-source playback, capture player[...] lines.
# Read-only on the app: uses existing UI, no config change, no whitelist change.
$ErrorActionPreference = 'Continue'
$adb = 'D:\dev\android-sdk\platform-tools\adb.exe'
$ev  = 'D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod\docs\evidence\source_p2_07'
$rows = @(1615, 1810, 2000)

function Shot($name) {
  & $adb shell screencap -p /sdcard/p07.png | Out-Null
  & $adb pull /sdcard/p07.png "$ev\$name.png" 2>&1 | Out-Null
}

& $adb shell am force-stop com.m3catvod
Start-Sleep -Seconds 3
& $adb shell am start -n com.m3catvod/.MainActivity | Out-Null
Start-Sleep -Seconds 15
& $adb shell input tap 1730 1710 | Out-Null; Start-Sleep -Seconds 5
& $adb shell input tap 435 552 | Out-Null; Start-Sleep -Seconds 26
Shot 'ui_search_k2'

$i = 0
foreach ($y in $rows) {
  $i++
  & $adb shell logcat -c
  & $adb shell input tap 297 1516 | Out-Null; Start-Sleep -Seconds 8
  & $adb shell input tap 800 $y | Out-Null; Start-Sleep -Seconds 11
  & $adb shell input tap 928 2059 | Out-Null; Start-Sleep -Seconds 14
  $log = & $adb shell logcat -d -s System.out:V flutter:V ExoPlayerImplInternal:V
  [System.IO.File]::WriteAllText("$ev\play_$i.log", ($log -join "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
  $hits = $log | Select-String 'player\[|PROXY hls status|PROXY media status|PLAYER init'
  "--- row $i (y=$y) ---"
  ($hits | Select-Object -First 4 | ForEach-Object { [string]$_ -replace '^\S+\s+\S+\s+\d+\s+\d+\s+\w\s+', '' })
  & $adb shell input keyevent KEYCODE_BACK | Out-Null; Start-Sleep -Seconds 3
  & $adb shell input keyevent KEYCODE_BACK | Out-Null; Start-Sleep -Seconds 4
}
Shot 'ui_after_rows'
'DONE'
