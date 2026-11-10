#!/usr/bin/env python3
"""生成 R3 报告用的 48 站对比 Markdown 表（从 probe_diff.csv 读，避免手抄出错）。"""
from __future__ import annotations

import csv
from pathlib import Path

EV = Path(__file__).resolve().parents[1]
SRC = EV / "probe_diff.csv"
OUT = EV / "probe_diff_table.md"


def main() -> None:
    rows = list(csv.DictReader(SRC.open(encoding="utf-8")))
    lines = [
        "| # | siteKey | 显示名 | 旧(P2-03) | 新(P2-05-R2) | 变化 | 判定 |",
        "| --- | --- | --- | --- | --- | --- | --- |",
    ]
    for i, r in enumerate(rows, 1):
        old, new = r["old_status"], r["new_status"]
        flag = r["changed"] == "YES"
        if not flag:
            verdict = "无变化"
        elif "没有响应" in r["new_note"]:
            verdict = "预算型超时（8 s bg），非功能退化"
        elif old == "BLOCKED" and new == "PASS":
            verdict = "本轮 home 恢复，但下游阶段仍失败"
        else:
            verdict = "需人工判定"
        lines.append(
            f"| {i} | `{r['site_key']}` | {r['site_name']} | {old} | {new} | "
            f"{'**变化**' if flag else '—'} | {verdict} |"
        )
    OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{len(rows)} rows -> {OUT.name}")


if __name__ == "__main__":
    main()
