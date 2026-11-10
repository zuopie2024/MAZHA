# SOURCE-P2-05-R2 真机取证脚本（A–K）
#
# 用法：powershell -File run_device_r2.ps1
# 说明：依赖当前 App 已在「搜索」页（有「最近搜索」chips）。
#       坐标基于 1856x2160 竖屏、右下纵向导航（2026-11-10 实测）。
#       每步独立一次 logcat dump，dump 后清空，避免探针把环形缓冲区冲掉。

$ErrorActionPreference = 'Stop'
$adb = 'D:\dev\android-sdk\platform-tools\adb.exe'
$ev = Split-Path -Parent $PSScriptRoot

$CHIP_BLACK = 230     # 黑色五叶草 第二季
$CHIP_ZOUMA = 500     # 走马上任
$CHIP_JIU = 790       # 救下蛟龙我坐拥整片大海
$CHIP_XINREN = 1150   # 新人教练金软景2
$CHIP_Y = 590
$CLEAR_X = 1725
$CLEAR_Y = 288

function Clear-Box {
    & $adb shell input tap $CLEAR_X $CLEAR_Y | Out-Null
    Start-Sleep -Milliseconds 1500
}

function Tap-Chip([int]$x) {
    & $adb shell input tap $x $CHIP_Y | Out-Null
}

function Dump-Log([string]$name) {
    $lines = & $adb logcat -d -s M3CatVod:V flutter:V 2>$null
    $keep = $lines | Select-String -Pattern 'AGG |SPIDER '
    $path = Join-Path $ev $name
    ($keep -join "`n") | Set-Content -Encoding utf8 $path
    Write-Host "  -> $name ($($keep.Count) lines)"
    & $adb shell logcat -c | Out-Null
    return ($keep -join "`n")
}

# ---------- A/D/E：abandoned 同 key 快速 busy / 无同 key 并发 / orphan 释放 ----------
$busySeen = $false
for ($i = 1; $i -le 3; $i++) {
    Write-Host "A: attempt $i"
    & $adb shell logcat -c | Out-Null
    Tap-Chip $CHIP_BLACK
    Start-Sleep -Seconds 10      # 让 Dm84 的 9s Dart 预算到点，若上游慢则进入 abandoned
    Clear-Box
    Tap-Chip $CHIP_BLACK
    Start-Sleep -Seconds 12
    $text = Dump-Log ("A_try{0}.log" -f $i)
    if ($text -match 'SPIDER busy key=Dm84') {
        $busySeen = $true
        Write-Host "  busy observed on attempt $i"
        break
    }
}

# ---------- B：旧任务结束后同 key 可重新执行 ----------
Write-Host "B: wait for orphan to finish, then reuse"
Start-Sleep -Seconds 32
& $adb shell logcat -c | Out-Null
Clear-Box
Tap-Chip $CHIP_BLACK
Start-Sleep -Seconds 12
Dump-Log 'B_reuse.log' | Out-Null

# ---------- F：连续切换关键词不覆盖 + G：15s 预算 ----------
Write-Host "F: rapid keyword switching"
& $adb shell logcat -c | Out-Null
foreach ($x in @($CHIP_ZOUMA, $CHIP_JIU, $CHIP_XINREN, $CHIP_BLACK)) {
    Tap-Chip $x
    Start-Sleep -Seconds 4
    Clear-Box
}
Tap-Chip $CHIP_JIU
Start-Sleep -Seconds 16
Dump-Log 'F_rapid_switch.log' | Out-Null

# ---------- H/I/J：质量隔离与观察源 ----------
Write-Host "H/I/J: isolation and observation sources"
& $adb shell logcat -c | Out-Null
Clear-Box
Tap-Chip $CHIP_ZOUMA
Start-Sleep -Seconds 12
Dump-Log 'H_isolated.log' | Out-Null

# ---------- 收尾快照 ----------
& $adb shell logcat -c | Out-Null
Start-Sleep -Seconds 2
Dump-Log 'tail_snapshot.log' | Out-Null

Write-Host "done. busy_seen=$busySeen"
