# SOURCE-P2-05 10 轮搜索回归驱动脚本（设备端）
# 用法：pwsh -File run_10_rounds.ps1
# 说明：每轮点击"最近搜索"第 2 个 chip（坐标 594,556），两个关键词交替；
#       每轮等待 16 s 让会话收敛，最后一次性导出 logcat。

$adb = "D:\dev\android-sdk\platform-tools\adb.exe"
$ev = "D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod\docs\evidence\source_p2_05"

& $adb shell am force-stop com.m3catvod
Start-Sleep -Seconds 2
& $adb shell logcat -c
& $adb shell am start -n com.m3catvod/.MainActivity | Out-Null
Start-Sleep -Seconds 10
& $adb shell input tap 1730 1700 | Out-Null   # dock: 搜索
Start-Sleep -Seconds 3

for ($i = 1; $i -le 10; $i++) {
    & $adb shell input tap 594 556 | Out-Null   # 最近搜索第 2 个 chip
    Start-Sleep -Seconds 17
    & $adb shell screencap -p "/sdcard/r$i.png" | Out-Null
    "$(Get-Date -Format 'HH:mm:ss') round=$i"
}

$out = & $adb logcat -d -s M3CatVod:V 2>$null
$out | Set-Content -Encoding utf8 (Join-Path $ev "rounds_10.log")
"lines=" + ($out | Measure-Object).Count
($out | Select-String -Pattern "AGG summary") | ForEach-Object { ($_.Line -replace '^.*?:\s', '') }
