#!/usr/bin/env python3
"""校验 release APK 的 DEX 里是否真的包含 ZXing 类。

背景：`com.google.zxing:core` 一直在 releaseRuntimeClasspath 上，但 release 构建开了
`isMinifyEnabled + isShrinkResources`，而 ProGuard 规则里没有 keep zxing；宿主代码
也没有任何编译期引用（spider jar 在运行期按名字用它），R8 就把整包裁掉了，真机上
spider 调用二维码生成时抛 NoClassDefFoundError 直接杀进程。

这个脚本只认字节：解开 APK 的 classes*.dex，按类描述符统计出现次数。
Gradle 里 resolved ≠ APK 里存在。

用法：
    python tool/verify_zxing_in_apk.py build/app/outputs/flutter-apk/app-release.apk

退出码：0 = 全部必需类存在；1 = 有缺失（打印缺失清单）。
"""

from __future__ import annotations

import sys
import zipfile
from pathlib import Path

# 崩溃栈直接涉及 EncodeHintType；其余是二维码生成链路上的关键类，
# 任何一个缺失都说明 R8 又在裁 zxing。
REQUIRED = [
    "com/google/zxing/EncodeHintType",
    "com/google/zxing/BarcodeFormat",
    "com/google/zxing/MultiFormatWriter",
    "com/google/zxing/common/BitMatrix",
    "com/google/zxing/qrcode/QRCodeWriter",
]

# 对照组：这些库有 keep 规则，理应一直在；如果它们也缺失，说明检查方式本身有问题。
CONTROL = ["okhttp3/OkHttpClient", "com/google/gson/Gson", "com/fongmi/quickjs"]


def dex_entries(apk: Path) -> list[str]:
    with zipfile.ZipFile(apk) as zf:
        return sorted(
            n for n in zf.namelist() if n.startswith("classes") and n.endswith(".dex")
        )


def count_in_dex(apk: Path, name: str, needle: str) -> int:
    with zipfile.ZipFile(apk) as zf:
        blob = zf.read(name)
    return blob.count(needle.encode("utf-8"))


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__)
        return 2

    apk = Path(argv[1])
    if not apk.is_file():
        print(f"APK 不存在：{apk}")
        return 2

    dexes = dex_entries(apk)
    if not dexes:
        print(f"APK 里没有 classes*.dex：{apk}")
        return 1

    print(f"APK     : {apk} ({apk.stat().st_size} B)")
    print(f"DEX     : {', '.join(dexes)}")

    total = {needle: 0 for needle in REQUIRED}
    control_total = {needle: 0 for needle in CONTROL}
    for dex in dexes:
        for needle in REQUIRED:
            total[needle] += count_in_dex(apk, dex, needle)
        for needle in CONTROL:
            control_total[needle] += count_in_dex(apk, dex, needle)

    missing = []
    print("\n-- ZXing 必需类 --")
    for needle in REQUIRED:
        hits = total[needle]
        print(f"  {'OK ' if hits else 'MISS'} {needle:<45} hits={hits}")
        if not hits:
            missing.append(needle)

    print("\n-- 对照组（有 keep 规则）--")
    for needle in CONTROL:
        hits = control_total[needle]
        print(f"  {'OK ' if hits else 'MISS'} {needle:<45} hits={hits}")

    if any(control_total[c] == 0 for c in CONTROL):
        print("\n对照组也缺失：检查脚本或 APK 解包方式有问题，不能据此判定 ZXing。")
        return 1

    if missing:
        print(f"\nFAIL：{len(missing)} 个 ZXing 类没进 APK → {', '.join(missing)}")
        print("提示：确认 android/app/proguard-rules.pro 里有 `-keep class com.google.zxing.** { *; }`")
        return 1

    print("\nPASS：ZXing 必需类都在 APK 的 DEX 里。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
