# M3CatVod 发布构建（ABI 受限）
#
# 背景：内核 com.github.catvod.utils.PackageAbi.get() 要求宿主 APK 内
#       「arm64-v8a」与「armeabi-v7a」二者恰有其一（源码 kernel/.../PackageAbi.java:20-29）。
#       同一 APK 同时含两个 ARM ABI → IllegalStateException: Expected one packaged ARM ABI
#       只含 x86_64 → 两个 ARM 都没有 → 同样抛异常（该分支不允许 x86_64-only 宿主）。
#
# 因此发布产物必须是 --split-per-abi 的单一 ABI APK：
#   app-arm64-v8a-release.apk  → 目标设备（SM-F721U 等 arm64 机）
#   app-armeabi-v7a-release.apk → 32 位 ARM 机（未在真机验证）
#   app-x86_64-release.apk     → 仅用于模拟器调试，内核初始化会抛异常，不可发布
#
# 用法：
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_release_abi.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_release_abi.ps1 -SkipBuild

param(
    [switch]$SkipBuild,
    [string]$Flutter = "D:\dev\flutter\bin\flutter.bat",
    [string]$JdkHome = "D:\dev\jdk21"
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

Add-Type -AssemblyName System.IO.Compression.FileSystem

function Get-ApkAbis {
    param([string]$Path)
    $zip = [System.IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $abis = @()
        foreach ($e in $zip.Entries) {
            if ($e.FullName -match '^lib/([^/]+)/[^/]+\.so$') {
                if ($abis -notcontains $Matches[1]) { $abis += $Matches[1] }
            }
        }
        return $abis
    } finally { $zip.Dispose() }
}

function Test-PackageAbi {
    param([string[]]$Abis)
    $arm64 = $Abis -contains "arm64-v8a"
    $arm32 = $Abis -contains "armeabi-v7a"
    if ($arm64 -eq $arm32) { return "FAIL(内核会抛 Expected one packaged ARM ABI)" }
    if ($arm64) { return "PASS(arm64-v8a)" }
    return "PASS(armeabi-v7a)"
}

if (-not $SkipBuild) {
    $env:JAVA_HOME = $JdkHome
    $env:Path = "$JdkHome\bin;$env:Path"
    & $Flutter build apk --release --split-per-abi
    if ($LASTEXITCODE -ne 0) { throw "flutter build 失败，退出码 $LASTEXITCODE" }
}

$out = Join-Path $root "build\app\outputs\flutter-apk"
$apks = Get-ChildItem $out -Filter "app-*-release.apk" | Sort-Object Name
if (-not $apks) { throw "未找到 split APK，位于 $out" }

"{0,-32} {1,12} {2,-26} {3,-40} {4}" -f "APK", "Bytes", "lib ABIs", "PackageAbi 判定", "SHA256"
foreach ($apk in $apks) {
    $abis = Get-ApkAbis -Path $apk.FullName
    $verdict = Test-PackageAbi -Abis $abis
    "{0,-32} {1,12:N0} {2,-26} {3,-40} {4}" -f $apk.Name, $apk.Length, ($abis -join ","), $verdict, (Get-FileHash $apk.FullName -Algorithm SHA256).Hash
}
""
"发布提示：只分发 arm64-v8a（或 armeabi-v7a）单一 ABI 的 APK；不要分发 app-release.apk（universal）与 x86_64。"
