#!/usr/bin/env python3
"""SOURCE-P2-05-R3 核查 B（v2）：前台预算 25s→10s 的影响面测量。

修正点：引擎的业务日志（`detail[key] -> …`、`player[key] -> …` 等）是在
`withTimeout` 返回**之后**才打印的，因此分类要按时间向后找同 key 的业务行，
而不是向前。

输出 `budget_impact.txt`：各入口 run 的 min/p50/max 与 ≥9 s 的样本。
"""
from __future__ import annotations

import re
from collections import defaultdict
from datetime import datetime
from pathlib import Path

WORK = Path(r"D:\Programs\DeepSeek Harness\ANDMD3")
EV = Path(__file__).resolve().parents[1]
DIRS = [
    WORK / "M3CatVod" / "docs" / "evidence" / "source_p2_05_r2",
    WORK / "M3CatVod" / "docs" / "evidence" / "source_p2_05_r1",
    WORK / "M3CatVod" / "docs" / "evidence" / "source_p2_05",
    WORK / "M3CatVod" / "docs" / "evidence" / "source_p2_03",
]
TS = re.compile(r"^(\d\d-\d\d \d\d:\d\d:\d\d\.\d+)")
DONE = re.compile(r"SPIDER done key=(?P<key>\S+) prio=\w+ run=(?P<run>\d+)ms")
BUSI = re.compile(r"(?P<kind>home|category|detail|player)\[(?P<key>[^\]]+)\]")


def parse_ts(line: str) -> datetime | None:
    m = TS.match(line)
    if not m:
        return None
    try:
        return datetime.strptime("2026-" + m.group(1), "%Y-%m-%d %H:%M:%S.%f")
    except ValueError:
        return None


def main() -> None:
    buckets: dict[str, list[int]] = defaultdict(list)
    samples: list[str] = []
    files = 0
    for d in DIRS:
        if not d.exists():
            continue
        for path in sorted(d.glob("*.log")):
            files += 1
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
            events = []
            for i, raw in enumerate(lines):
                ts = parse_ts(raw)
                if ts is None:
                    continue
                if DONE.search(raw):
                    events.append((i, ts, "done", DONE.search(raw).groupdict()))
                m = BUSI.search(raw)
                if m:
                    events.append((i, ts, "busi", m.groupdict()))
            for idx, (i, ts, kind, g) in enumerate(events):
                if kind != "done":
                    continue
                key, run = g["key"], int(g["run"])
                label = "search/unlabeled"
                for j, ts2, kind2, g2 in events[idx + 1:]:
                    if ts2 - ts > __import__("datetime").timedelta(seconds=3):
                        break
                    if kind2 == "busi" and g2["key"] == key:
                        label = g2["kind"]
                        break
                buckets[label].append(run)
                if run >= 9000 and len(samples) < 15:
                    samples.append(f"{path.name}: {label}[{key}] run={run}ms")

    out = ["entry,runs,min_ms,p50_ms,max_ms,over_9000ms"]
    for kind in sorted(buckets):
        runs = sorted(buckets[kind])
        out.append(f"{kind},{len(runs)},{runs[0]},{runs[len(runs)//2]},{runs[-1]},"
                   f"{sum(1 for r in runs if r >= 9000)}")
    out.append("")
    out.append(f"logs scanned: {files}")
    out.extend(f"near-limit {s}" for s in samples)
    text = "\n".join(out) + "\n"
    (EV / "budget_impact.txt").write_text(text, encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
