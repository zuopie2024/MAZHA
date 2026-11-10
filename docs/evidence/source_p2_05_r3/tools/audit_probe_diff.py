#!/usr/bin/env python3
"""SOURCE-P2-05-R3 核查 C：48 站探针状态逐站对比。

对比两轮：
  OLD = P2-03 期间 `docs/evidence/source_p1_02/probe_run_2026-11-09.log`
        （PROBE_SUMMARY pass=25 partial=13 blocked=5 fail=5）
  NEW = P2-05-R2 `docs/evidence/source_p2_05_r3/probe_run_p2_05_r2.log`
        （PROBE_SUMMARY pass=25 partial=11 blocked=8 fail=4）

输出：
  probe_diff.csv        —— site_key / name / old / new / 变化 / home 两轮状态 / 异常原文
  probe_diff_summary.txt—— 变化计数、从 PARTIAL→BLOCKED、FAIL→其他、预算型超时 vs 真异常
"""
from __future__ import annotations

import json
import re
from collections import Counter
from pathlib import Path

WORK = Path(r"D:\Programs\DeepSeek Harness\ANDMD3\M3CatVod")
EV = Path(__file__).resolve().parents[1]
OLD = WORK / "docs/evidence/source_p1_02/probe_run_2026-11-09.log"
NEW = EV / "probe_run_p2_05_r2.log"
REC = re.compile(r"PROBE (\{.*\})\s*$")


def load(path: Path) -> dict[str, dict]:
    sites: dict[str, dict] = {}
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        m = REC.search(raw)
        if not m:
            continue
        try:
            rec = json.loads(m.group(1))
        except json.JSONDecodeError:
            continue
        key = rec.get("site_key") or rec.get("site_name") or "?"
        sites.setdefault(key, {"name": rec.get("site_name", ""), "stages": {}})
        sites[key]["stages"][rec.get("stage", "?")] = rec
    return sites


def verdict(rec_map: dict) -> tuple[str, str, str]:
    """从阶段记录推出站点级状态 + home 状态 + 异常原文。"""
    home = rec_map.get("home", {})
    statuses = {s: r.get("status", "") for s, r in rec_map.items()}
    exc = home.get("exception_type", "") or ""
    msg = (home.get("exception_message", "") or "")[:180]
    if rec_map.get("instantiate", {}).get("status") == "FAIL":
        return "FAIL", statuses.get("home", "NOT_TESTED"), f"instantiate: {exc} {msg}".strip()
    h = statuses.get("home", "NOT_TESTED")
    if h == "PASS":
        # 只要 home 有数据就算 PASS；search/detail 的问题单独列在异常列
        bad = [f"{s}={st}" for s, st in statuses.items() if st in ("FAIL", "BLOCKED")]
        return "PASS", h, "; ".join(bad[:3])
    if h == "PARTIAL":
        return "PARTIAL", h, msg
    if h == "BLOCKED":
        return "BLOCKED", h, msg
    if h == "FAIL":
        return "FAIL", h, f"{exc} {msg}".strip()
    return "UNKNOWN", h, msg


def main() -> None:
    old, new = load(OLD), load(NEW)
    keys = sorted(set(old) | set(new))
    rows = []
    for k in keys:
        o = verdict(old[k]["stages"]) if k in old else ("MISSING", "", "")
        n = verdict(new[k]["stages"]) if k in new else ("MISSING", "", "")
        rows.append((k, (new.get(k) or old[k])["name"], o, n))

    with (EV / "probe_diff.csv").open("w", encoding="utf-8", newline="") as fh:
        fh.write("site_key,site_name,old_status,new_status,changed,old_home,new_home,old_note,new_note\n")
        for k, name, o, n in rows:
            changed = "YES" if o[0] != n[0] else ""
            fh.write(
                f"\"{k}\",\"{name}\",{o[0]},{n[0]},{changed},{o[1]},{n[1]},"
                f"\"{o[2].replace(chr(34), chr(39))}\",\"{n[2].replace(chr(34), chr(39))}\"\n"
            )

    old_c = Counter(r[2][0] for r in rows)
    new_c = Counter(r[3][0] for r in rows)
    changed = [r for r in rows if r[2][0] != r[3][0]]
    p2b = [r for r in changed if r[2][0] == "PARTIAL" and r[3][0] == "BLOCKED"]
    f2x = [r for r in changed if r[2][0] == "FAIL" and r[3][0] != "FAIL"]
    budget_like = [r for r in changed if "没有响应" in r[3][2]]

    lines = [
        f"OLD = {OLD.name}: {dict(old_c)}",
        f"NEW = {NEW.name}: {dict(new_c)}",
        f"changed sites: {len(changed)}",
        "",
        "PARTIAL → BLOCKED:",
        *[f"  {r[0]} ({r[1]}): old={r[2][0]}/{r[2][1]} new={r[3][0]}/{r[3][1]} | {r[3][2]}" for r in p2b],
        "",
        "FAIL → 其他:",
        *[f"  {r[0]} ({r[1]}): {r[2][0]} → {r[3][0]} | old_note={r[2][2]} | new_note={r[3][2]}" for r in f2x],
        "",
        "全部变化:",
        *[f"  {r[0]} ({r[1]}): {r[2][0]} → {r[3][0]} | new_note={r[3][2]}" for r in changed],
        "",
        f"新状态里含「没有响应」(预算型超时) 的变化站点数: {len(budget_like)}",
    ]
    (EV / "probe_diff_summary.txt").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
