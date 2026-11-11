# SOURCE-P2-07 batch 4: reach 光影 via 奶酪 chip filter (sheet has 奶酪 + 光影).
$ErrorActionPreference = 'Continue'
$adb = 'D:\dev\android-sdk\platform-tools\adb.exe'
$ev  = 'D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod\docs\evidence\source_p2_07'

& $adb shell am force-stop com.m3catvod
Start-Sleep -Seconds 3
& $adb shell am start -n com.m3catvod/.MainActivity | Out-Null
Start-Sleep -Seconds 15
& $adb shell input tap 1730 1710 | Out-Null; Start-Sleep -Seconds 5
& $adb shell input tap 150 552 | Out-Null; Start-Sleep -Seconds 26
& $adb shell input tap 1050 570 | Out-Null; Start-Sleep -Seconds 3
& $adb shell input tap 297 1516 | Out-Null; Start-Sleep -Seconds 9
& $adb shell screencap -p /sdcard/p07b.png | Out-Null
& $adb pull /sdcard/p07b.png "$ev\ui_sheet_nailao.png" 2>&1 | Out-Null

& $adb shell logcat -c
& $adb shell input tap 800 1810 | Out-Null; Start-Sleep -Seconds 11
& $adb shell input tap 928 2059 | Out-Null; Start-Sleep -Seconds 16
$log = & $adb shell logcat -d -s System.out:V flutter:V ExoPlayerImplInternal:V
[System.IO.File]::WriteAllText("$ev\play_guangying.log", ($log -join "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
($log | Select-String 'PLAYER page create site=|PROXY hls status|PROXY media status|PLAYER init ok|PLAYER init failed|AGG playback' | ForEach-Object { [string]$_ -replace '^\S+\s+\S+\s+\d+\s+\d+\s+\w\s+', '' } | Select-Object -First 10)
'DONE4'
