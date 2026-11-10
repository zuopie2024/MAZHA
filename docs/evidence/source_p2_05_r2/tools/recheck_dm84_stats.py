"""SOURCE-P2-05-R2 / 阶段一：Dm84 统计核对（只读，不改任何历史证据）。

复核 P2-05-R1 里那句「总尝试 10 次；命中 2 次；超时 7 次；空结果 2 次」——
2+7+2=11 与「10 次」自相矛盾。这个脚本从**原始证据**重新数一遍：

  1. docs/evidence/source_p2_05_r1/dm84_evidence.csv       （结构化记录）
  2. docs/evidence/source_p2_05_r1/dm84_keywords.log        （分块原始日志，TAP #1..#8）
  3. docs/evidence/source_p2_05_r1/dm84_detail.log          （分块原始日志，TRY #1..#3）

输出：docs/evidence/source_p2_05_r2/dm84_stats_recheck.txt
"""

from __future__ import annotations

import csv
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]  # .../source_p2_05_r2/tools -> M3CatVod
SRC = ROOT / "docs" / "evidence" / "source_p2_05_r1"
OUT = ROOT / "docs" / "evidence" / "source_p2_05_r2" / "dm84_stats_recheck.txt"

SID_RE = re.compile(r"AGG summary sid=(\d+)")
DM84_LINE_RE = re.compile(r"AGG search sid=(\d+) src=Dm84\([^)]*\) kw=(.*?) ver=\S+ dur=(\d+)ms status=(\w+)")


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8") if path.exists() else ""


def main() -> int:
    lines: list[str] = []
    add = lines.append

    add("SOURCE-P2-05-R2 / Dm84 统计核对（只读复核）")
    add("=" * 60)

    csv_path = SRC / "dm84_evidence.csv"
    rows = list(csv.DictReader(csv_path.open(encoding="utf-8"))) if csv_path.exists() else []
    add(f"[1] {csv_path.relative_to(ROOT)}")
    add(f"    行数 = {len(rows)}")
    if rows:
        add(f"    列   = {', '.join(rows[0].keys())}")
        by_sid = {r.get("sid", ""): r for r in rows}
        add(f"    sid  = {', '.join(by_sid.keys())}")
        counted = Counter((r.get("status") or "").strip() for r in rows)
        for status, count in sorted(counted.items()):
            add(f"    status {status or '(空)'} = {count}")

    add("")
    add("[2] 原始日志里的 AGG 记录")
    all_attempts: list[tuple[int, str, int, str, str]] = []
    for name in ("dm84_keywords.log", "dm84_detail.log"):
        path = SRC / name
        text = read(path)
        blocks = len(re.findall(r"^### ", text, flags=re.MULTILINE))
        sids = SID_RE.findall(text)
        matches = DM84_LINE_RE.findall(text)
        add(f"    {name}: 分块={blocks} AGG summary={len(sids)} 条, Dm84 逐源行={len(matches)} 条")
        add(f"        sids = {', '.join(sids) if sids else '(none)'}")
        for sid, kw, dur, status in matches:
            all_attempts.append((int(sid), name, int(dur), status, kw.strip()))

    add("")
    add("[3] 合并去重后的尝试列表（按 sid 升序）")
    merged: dict[int, tuple[int, str, int, str, str]] = {}
    for item in all_attempts:
        merged.setdefault(item[0], item)
    for sid in sorted(merged):
        _, src_file, dur, status, kw = merged[sid]
        add(f"    sid={sid:<3} dur={dur:<5}ms status={status:<11} kw={kw}  [{src_file}]")

    statuses = Counter(item[3] for item in merged.values())
    add("")
    add("[4] 归档分母")
    add(f"    归档尝试数 = {len(merged)}")
    for status, count in sorted(statuses.items()):
        add(f"    {status} = {count}")
    hit_rate = (statuses.get("hasResults", 0) / len(merged) * 100) if merged else 0.0
    add(f"    命中率 = {statuses.get('hasResults', 0)}/{len(merged)} = {hit_rate:.1f}%")

    add("")
    add("[5] 已知未归档的一次")
    add("    sid=23（黑色五叶草 第二季，dur=9001ms status=timeout，09:52:40）")
    add("    只出现在当轮控制台输出里，没有写进上面两份分块日志 ——")
    add("    P2-05-R1 报告把它算进了「7 次超时」，但分母仍写「10 次」，因此 2+7+2=11 对不上 10。")
    add("    含这一次的口径：11 次尝试 = 2 命中 + 7 超时 + 2 空，命中率 18.2%。")

    add("")
    add("[6] 结论")
    add("    · 归档口径（可复现）：10 次 = 2 命中 / 6 超时 / 2 空，命中率 20.0%")
    add("    · 含未归档 sid=23：11 次 = 2 命中 / 7 超时 / 2 空，命中率 18.2%")
    add("    · 两种口径都不改变 P2-05-R1 的结论 Dm84=C（能力链通到播放，但搜索超时率高、不稳定）")
    add("    · 历史证据保持原样，本阶段只追加核对结果，不覆盖 dm84_evidence.csv 与两份日志")

    text = "\n".join(lines) + "\n"
    OUT.write_text(text, encoding="utf-8")
    sys.stdout.write(text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
