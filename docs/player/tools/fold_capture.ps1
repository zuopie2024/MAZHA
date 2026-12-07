# P8 半折叠取证脚本（需要人手动折叠设备时运行）
#
# 用法（PowerShell）：
#   .\fold_capture.ps1 -Seconds 60 -Out C:\pt\p8\fold
#
# 运行后请在 60 秒内：把 Fold6 从完全展开缓慢折到约 110°（V 形）→ 停 5 秒 → 再展开。
# 脚本每 1 秒存一张 screencap，并同时记录系统折叠状态与 App 的 PLAYERWIN 判定日志。

param(
    [int]$Seconds = 60,
    [string]$Out = "C:\pt\p8\fold"
)

$ErrorActionPreference = "Continue"
$adb = "D:\dev\android-sdk\platform-tools\adb.exe"
$pkg = "com.m3catvod"
$devLog = "/sdcard/Android/data/$pkg/files/source_03_b.log"

New-Item -ItemType Directory -Force -Path $Out | Out-Null
$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$csv = Join-Path $Out "states_$stamp.txt"

"# t,deviceState,foldState,rotation,windowSize" | Out-File -FilePath $csv -Encoding utf8

$end = (Get-Date).AddSeconds($Seconds)
$i = 0
while ((Get-Date) -lt $end) {
    $i++
    $t = (Get-Date).ToString("HH:mm:ss.fff")

    $dump = & $adb shell dumpsys window displays 2>$null
    $devState = ($dump | Select-String -Pattern "mDeviceState=" | Select-Object -First 1) -replace ".*mDeviceState=", ""
    $foldState = ($dump | Select-String -Pattern "mFoldState=" | Select-Object -First 1) -replace ".*mFoldState=", ""
    $rot = ((& $adb shell dumpsys input 2>$null) | Select-String -Pattern "SurfaceOrientation" | Select-Object -First 1) -replace ".*SurfaceOrientation:\s*", ""
    $size = ((& $adb shell wm size 2>$null) | Select-String -Pattern "Physical size") -replace ".*Physical size:\s*", ""

    "$t,$devState,$foldState,$rot,$size" | Out-File -FilePath $csv -Append -Encoding utf8

    $png = Join-Path $Out ("f_" + $i.ToString("000") + ".png")
    & $adb shell screencap -p /sdcard/p8_tmp.png 2>$null | Out-Null
    & $adb pull /sdcard/p8_tmp.png $png 2>$null | Out-Null

    Start-Sleep -Milliseconds 1000
}

& $adb pull $devLog (Join-Path $Out "source_03_b.log") 2>$null | Out-Null
$log = Join-Path $Out "source_03_b.log"
if (Test-Path $log) {
    Select-String -Path $log -Pattern "PLAYERWIN" | Select-Object -Last 60 |
        ForEach-Object { $_.Line } | Out-File (Join-Path $Out "playerwin.txt") -Encoding utf8
}

Write-Host "done: $Out ($i frames)"
