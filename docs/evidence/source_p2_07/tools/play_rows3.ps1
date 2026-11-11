# SOURCE-P2-07 batch 2: aggregate search 走马上任 (5 sources) + per-row playback capture.
$ErrorActionPreference = 'Continue'
$adb = 'D:\dev\android-sdk\platform-tools\adb.exe'
$ev  = 'D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod\docs\evidence\source_p2_07'

& $adb shell am force-stop com.m3catvod
Start-Sleep -Seconds 3
& $adb shell am start -n com.m3catvod/.MainActivity | Out-Null
Start-Sleep -Seconds 15
& $adb shell input tap 1730 1710 | Out-Null; Start-Sleep -Seconds 5
& $adb shell input tap 770 552 | Out-Null; Start-Sleep -Seconds 26

$i = 0
foreach ($step in @(@(1615), @(1810), @(2000), @(2000, 1), @(1810, 1), @(1615, 1))) {
  $i++
  $y = $step[0]
  $scroll = $step.Count -gt 1
  if ($scroll) {
    & $adb shell input swipe 900 1900 900 1500 260 | Out-Null
    Start-Sleep -Seconds 2
  }
  & $adb shell logcat -c
  & $adb shell input tap 297 1516 | Out-Null; Start-Sleep -Seconds 8
  & $adb shell input tap 800 $y | Out-Null; Start-Sleep -Seconds 11
  & $adb shell input tap 928 2059 | Out-Null; Start-Sleep -Seconds 13
  $log = & $adb shell logcat -d -s System.out:V flutter:V ExoPlayerImplInternal:V
  [System.IO.File]::WriteAllText("$ev\row3_$i.log", ($log -join "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
  $site = ($log | Select-String 'PLAYER page create site=' | Select-Object -First 1)
  $ct   = ($log | Select-String 'PROXY media status' | Select-Object -First 2)
  "--- row3_$i y=$y scroll=$scroll ---"
  if ($site) { [string]$site -replace '^.*?flutter\s*:\s*', '' }
  ($ct | ForEach-Object { [string]$_ -replace '^.*?System\.out\s*:\s*', '' })
  & $adb shell input keyevent KEYCODE_BACK | Out-Null; Start-Sleep -Seconds 3
  & $adb shell input keyevent KEYCODE_BACK | Out-Null; Start-Sleep -Seconds 4
}
'DONE3'
