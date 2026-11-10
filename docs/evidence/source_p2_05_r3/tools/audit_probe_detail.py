#!/usr/bin/env python3
"""核查 C 补充：把发生变化站点的逐阶段状态与耗时并列，判断是预算型超时还是真异常。"""
from __future__ import annotations

import json
import re
from pathlib import Path

WORK = Path(r"D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod")
EV = WORK / "docs/evidence/source_p2_05_r3"
OLD = WORK / "docs/evidence/source_p1_02/probe_run_2026-11-09.log"
NEW = EV / "probe_run_p2_05_r2.log"
REC = re.compile(r"PROBE (\{.*\})\s*$")
TARGETS = ["MTV", "UC", "厂长", "吃瓜", "剧圈"]


def load(path: Path) -> dict[str, dict[str, dict]]:
    out: dict[str, dict[str, dict]] = {}
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        m = REC.search(raw)
        if not m:
            continue
        rec = json.loads(m.group(1))
        out.setdefault(rec["site_key"], {})[rec["stage"]] = rec
    return out


def main() -> None:
    old, new = load(OLD), load(NEW)
    rows = ["site_key,stage,old_status,old_ms,old_note,new_status,new_ms,new_note"]
    for key in TARGETS:
        for stage in ("instantiate", "init", "home", "category", "search", "detail", "player"):
            a = old.get(key, {}).get(stage)
            b = new.get(key, {}).get(stage)
            if not a and not b:
                continue
            a = a or {}
            b = b or {}
            rows.append(
                f"{key},{stage},{a.get('status','-')},{a.get('duration_ms','-')},"
                f"\"{(a.get('exception_type','') or a.get('note',''))[:60]}\","
                f"{b.get('status','-')},{b.get('duration_ms','-')},"
                f"\"{(b.get('exception_type','') or b.get('note',''))[:60]}\""
            )
    text = "\n".join(rows)
    (EV / "probe_diff_detail.csv").write_text(text + "\n", encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
