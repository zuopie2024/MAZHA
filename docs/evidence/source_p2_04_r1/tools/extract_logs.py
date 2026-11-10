# -*- coding: utf-8 -*-
"""Extract per-site evidence slices from the R1 re-run log (read-only)."""
import io
import os
import re

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(BASE, "probe_rerun.log")
PROBE_RE = re.compile(r"PROBE (\{.*\})\s*$")


def pick(keys, out_name, header):
    lines = []
    with io.open(SRC, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            m = PROBE_RE.search(line.rstrip())
            if not m:
                continue
            if any('"site_key":"%s"' % k in m.group(1) for k in keys):
                ts = line.split(" M3CatVod: ")[0]
                lines.append(ts + " | " + m.group(1))
    path = os.path.join(BASE, out_name)
    with io.open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(header + "\n\n")
        fh.write("\n".join(lines) + "\n")
    print(out_name, len(lines), "lines")


pick(
    ["Dm84"],
    "dm84_recheck.log",
    "# SOURCE-P2-04-R1 / Dm84 (巴士┃动漫) 补验原始 PROBE 记录\n"
    "# 来源：设备 RFCX61NMQQM，APK BAC20F36…5E85，订阅 http://www.xn--sss604efuw.cc/tv\n"
    "# 记录格式：<logcat 时间戳> | <PROBE JSON>\n"
    "# 说明：本文件只搬运原始日志，未做任何改写；player 阶段返回 346 B 头信息，未返回 url。",
)

pick(
    ["玩偶", "Dm84"],
    "priority_source_test.log",
    "# SOURCE-P2-04-R1 / 重点站源补验原始 PROBE 记录（玩偶 + 巴士 Dm84）\n"
    "# 玩偶：本轮 home/search/detail 全 PASS；player 阶段未在本轮重跑（OAuth 阻塞见 P2-04 记录）\n"
    "# 巴士 Dm84：search 返回空列表，detail 正常，player 未返回 url\n"
    "# 记录格式：<logcat 时间戳> | <PROBE JSON>",
)
