# 打包 / 调试脚本（Windows PowerShell 7）
# 本机工具链（2026-10-27 实测可用）：
#   Flutter 3.47.8  D:\dev\flutter
#   Android SDK     D:\dev\android-sdk   (platforms android-37.0 / android-36, build-tools 37.0.0 / 36.0.0, NDK r28c)
#   JDK 21          D:\dev\jdk21
# 用法：pwsh -File scripts/build.ps1 [-Mode release|debug|bundle] [-Split perAbi|universal]
param(
    [ValidateSet('release', 'debug', 'bundle')]
    [string]$Mode = 'release',
    [ValidateSet('perAbi', 'universal')]
    [string]$Split = 'universal'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

# —— 工具链环境（按本机安装路径，换机器改这三行）——
$env:JAVA_HOME = 'D:\dev\jdk21'
$env:ANDROID_HOME = 'D:\dev\android-sdk'
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:PATH = "D:\dev\flutter\bin;$env:ANDROID_HOME\platform-tools;$env:JAVA_HOME\bin;$env:PATH"

Write-Host '== 0. 环境检查 ==' -ForegroundColor Cyan
flutter --version
java -version

Write-Host '== 1. 依赖 ==' -ForegroundColor Cyan
flutter pub get

Write-Host '== 2. 静态检查（0 error / 0 warning 才算过）==' -ForegroundColor Cyan
flutter analyze --no-fatal-infos

Write-Host '== 3. 单测 + 整壳冒烟 ==' -ForegroundColor Cyan
flutter test

Write-Host '== 4. 构建 ==' -ForegroundColor Cyan
switch ($Mode) {
    'release' {
        if ($Split -eq 'perAbi') {
            flutter build apk --release --split-per-abi --tree-shake-icons
        } else {
            flutter build apk --release --tree-shake-icons
        }
    }
    'debug' { flutter build apk --debug }
    'bundle' { flutter build appbundle --release --tree-shake-icons }
}

Write-Host '== 5. 产物 ==' -ForegroundColor Cyan
Get-ChildItem build\app\outputs\flutter-apk, build\app\outputs\bundle -Recurse -Include *.apk, *.aab -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending |
    Select-Object FullName, @{n = 'MB'; e = { [math]::Round($_.Length / 1MB, 1) } }, LastWriteTime |
    Format-Table -AutoSize

Write-Host ''
Write-Host '安装 / 调试：' -ForegroundColor Green
Write-Host '  adb devices -l'
Write-Host '  adb install -r build\app\outputs\flutter-apk\app-release.apk      # 包名 com.m3catvod'
Write-Host '  adb install -r build\app\outputs\flutter-apk\app-debug.apk        # 包名 com.m3catvod.dev'
Write-Host '  adb shell am start -n com.m3catvod/com.m3catvod.MainActivity'
Write-Host '  flutter run --debug            # 热重载'
Write-Host '  adb logcat -s M3CatVod flutter'
