# -*- coding: utf-8 -*-
"""SOURCE-P2-04 阶段 2：把真机探针原始日志解析成 48 站 × 7 阶段矩阵。

输入：docs/evidence/source_p2_04/probe_and_search.log（adb logcat -s M3CatVod:V 原始输出）
输出：
  live_stages.csv   —— 一行一条阶段记录
  live_sites.csv    —— 一行一个站源（含各阶段结论）
  live_summary.txt  —— 统计口径
"""
import csv
import io
import json
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
EVID = os.path.dirname(HERE)
LOG = os.path.join(EVID, "probe_and_search.log")
STAGES = ["instantiate", "init", "home", "category", "search", "detail", "player"]


def main():
    stage_rows = []
    sites = {}
    order = []
    with io.open(LOG, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            if " PROBE {" not in line:
                continue
            payload = line[line.index("PROBE {") + len("PROBE "):].strip()
            try:
                rec = json.loads(payload)
            except Exception:
                continue
            key = rec.get("site_key") or ""
            stage_rows.append({
                "sourceKey": key,
                "sourceName": rec.get("site_name", ""),
                "api": rec.get("api", ""),
                "type": rec.get("site_type", ""),
                "stage": rec.get("stage", ""),
                "status": rec.get("status", ""),
                "durationMs": rec.get("duration_ms", 0),
                "returnLength": rec.get("return_length", 0),
                "hasClass": int(bool(rec.get("has_class"))),
                "classCount": rec.get("class_count", 0),
                "hasList": int(bool(rec.get("has_list"))),
                "listCount": rec.get("list_count", 0),
                "hasVodId": int(bool(rec.get("has_vod_id"))),
                "vodIdCount": rec.get("vod_id_count", 0),
                "exceptionType": rec.get("exception_type", ""),
                "exceptionMessage": (rec.get("exception_message", "") or "")[:180],
                "note": (rec.get("note", "") or "")[:160],
            })
            if key not in sites:
                sites[key] = {
                    "sourceKey": key,
                    "sourceName": rec.get("site_name", ""),
                    "api": rec.get("api", ""),
                    "type": rec.get("site_type", ""),
                }
                order.append(key)
            state = sites[key]
            state[rec.get("stage", "")] = rec.get("status", "")
            state[rec.get("stage", "") + "_note"] = (rec.get("note", "") or "")[:120]
            if rec.get("stage") == "search":
                state["searchResultCount"] = rec.get("list_count", 0)
                state["searchDurationMs"] = rec.get("duration_ms", 0)
                state["searchException"] = rec.get("exception_type", "")

    with io.open(os.path.join(EVID, "live_stages.csv"), "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(stage_rows[0].keys()))
        w.writeheader()
        w.writerows(stage_rows)

    fields = ["sourceKey", "sourceName", "api", "type"] + STAGES
    fields += ["searchResultCount", "searchDurationMs", "searchException", "search_note"]
    with io.open(os.path.join(EVID, "live_sites.csv"), "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields, extrasaction="ignore")
        w.writeheader()
        for key in order:
            w.writerow(sites[key])

    def count(stage, status):
        return sum(1 for r in stage_rows if r["stage"] == stage and r["status"] == status)

    lines = ["sites=%d stages_logged=%d" % (len(order), len(stage_rows))]
    for stage in STAGES:
        parts = []
        for status in ("PASS", "PARTIAL", "BLOCKED", "FAIL", "NOT_TESTED", "NOT_APPLICABLE"):
            n = count(stage, status)
            if n:
                parts.append("%s=%d" % (status, n))
        lines.append("%-11s %s" % (stage + ":", " ".join(parts)))
    search_ok = [k for k in order if sites[k].get("search") == "PASS"]
    lines.append("search PASS sites: %s" % ",".join(search_ok))
    with io.open(os.path.join(EVID, "live_summary.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
