# -*- coding: utf-8 -*-
"""SOURCE-P2-04 证据重建：从原始日志与订阅 JSON 重新生成 CSV（避免 PowerShell 文本转码损坏）。

日志里 `PROBE {json}` 的字段是设备侧真值（含 site_key/site_name/api/site_type），
订阅 JSON 只用来补 searchable / quickSearch / ext 三个静态字段（按 api 关联）。
"""
import csv
import io
import json
import os

EV = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
ROOT = os.path.abspath(os.path.join(EV, "..", "..", "..", ".."))
LOG = os.path.join(EV, "probe_and_search.log")
SUB = os.path.join(ROOT, "_sub_new.clean.json")


def read_sub():
    raw = io.open(SUB, encoding="utf-8", errors="replace").read()
    data = json.loads(raw[raw.find("{"):])
    counts = {}
    for s in data.get("sites", []):
        counts[s.get("api") or ""] = counts.get(s.get("api") or "", 0) + 1
    out = {}
    for s in data.get("sites", []):
        api = s.get("api") or ""
        ext = s.get("ext")
        ext_text = "" if ext is None else (ext if isinstance(ext, str) else json.dumps(ext, ensure_ascii=False))
        ambiguous = counts.get(api, 0) > 1
        out[api] = {
            "searchable": "?" if ambiguous else s.get("searchable", ""),
            "quickSearch": "?" if ambiguous else s.get("quickSearch", ""),
            "type": s.get("type", ""),
            "extLen": len(ext_text),
            "cloudExt": "1" if "cloud-drive" in ext_text.lower() else "0",
        }
    return out


def parse_probe():
    records = []
    with io.open(LOG, encoding="utf-8", errors="replace") as fh:
        for line in fh:
            idx = line.find("PROBE {")
            if idx < 0:
                continue
            body = line[idx + len("PROBE "):].strip()
            try:
                records.append(json.loads(body))
            except Exception:
                continue
    return records


def main():
    sub = read_sub()
    recs = parse_probe()
    if not recs:
        raise SystemExit("no PROBE records")

    sites = {}
    order = []
    for r in recs:
        key = r.get("site_key") or ""
        if key not in sites:
            sites[key] = {"key": key, "name": r.get("site_name", ""), "api": r.get("api", ""),
                          "type": r.get("site_type", ""), "stages": []}
            order.append(key)
        sites[key]["stages"].append(r)

    with io.open(os.path.join(EV, "live_stages.csv"), "w", encoding="utf-8", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["sourceKey", "sourceName", "api", "type", "stage", "status", "durationMs",
                    "returnLength", "classCount", "listCount", "vodIdCount", "exceptionType",
                    "exceptionMessage", "note"])
        for key in order:
            s = sites[key]
            for r in s["stages"]:
                w.writerow([key, s["name"], s["api"], s["type"], r.get("stage", ""), r.get("status", ""),
                            r.get("duration_ms", ""), r.get("return_length", ""), r.get("class_count", ""),
                            r.get("list_count", ""), r.get("vod_id_count", ""), r.get("exception_type", ""),
                            (r.get("exception_message") or "")[:200], (r.get("note") or "")[:160]])

    stage_names = ["instantiate", "init", "home", "category", "search", "detail", "player"]
    with io.open(os.path.join(EV, "live_sites.csv"), "w", encoding="utf-8", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["sourceKey", "sourceName", "api", "type"] + stage_names +
                   ["searchResultCount", "searchDurationMs", "searchException", "search_note"])
        for key in order:
            s = sites[key]
            row = [key, s["name"], s["api"], s["type"]]
            by_stage = {r.get("stage"): r for r in s["stages"]}
            for st in stage_names:
                row.append(by_stage.get(st, {}).get("status", ""))
            sr = by_stage.get("search", {})
            row += [sr.get("list_count", 0), sr.get("duration_ms", 0), sr.get("exception_type", ""),
                    (sr.get("note") or "")[:120]]
            w.writerow(row)

    with io.open(os.path.join(EV, "static_sites.csv"), "w", encoding="utf-8", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["sourceKey", "sourceName", "type", "api", "searchable", "quickSearch", "extLen", "cloudExt"])
        for key in order:
            s = sites[key]
            meta = sub.get(s["api"], {})
            w.writerow([key, s["name"], s["type"], s["api"], meta.get("searchable", ""),
                        meta.get("quickSearch", ""), meta.get("extLen", ""), meta.get("cloudExt", "")])

    # 汇总
    total = len(order)
    stat = {
        "sites": total,
        "searchable": sum(1 for k in order if sub.get(sites[k]["api"], {}).get("searchable") == 1),
        "quick": sum(1 for k in order if sub.get(sites[k]["api"], {}).get("quickSearch") == 1),
        "java": sum(1 for k in order if "spider" in sites[k]["api"] and "js" not in sites[k]["api"]),
        "js": sum(1 for k in order if "js" in sites[k]["api"] or sites[k]["api"].endswith(".js")),
        "cloud": sum(1 for k in order if sub.get(sites[k]["api"], {}).get("cloudExt") == "1"),
    }
    per_stage = {}
    for st in stage_names:
        c = {}
        for k in order:
            row = next((r for r in sites[k]["stages"] if r.get("stage") == st), None)
            status = row.get("status", "") if row else ""
            c[status] = c.get(status, 0) + 1
        per_stage[st] = c

    with io.open(os.path.join(EV, "static_summary.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("sites=%d searchable=%d quick=%d java=%d js=%d cloud_ext=%d\n" % (
            stat["sites"], stat["searchable"], stat["quick"], stat["java"], stat["js"], stat["cloud"]))
        for st in stage_names:
            fh.write("%s: %s\n" % (st, json.dumps(per_stage[st], ensure_ascii=False, sort_keys=True)))

    # 48 站表
    lines = ["| # | key | name | type | api | searchable | quick | home | category | search | detail | player |",
             "| - | --- | ---- | ---- | --- | ---------: | ----: | ---- | -------- | ------ | ------ | ------ |"]
    for i, key in enumerate(order, 1):
        s = sites[key]
        meta = sub.get(s["api"], {})
        by = {r.get("stage"): r.get("status", "") for r in s["stages"]}
        lines.append("| %d | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
            i, key, s["name"], s["type"], "spider" if "csp_" in s["api"] else "drpy",
            meta.get("searchable", ""), meta.get("quickSearch", ""),
            by.get("home", ""), by.get("category", ""), by.get("search", ""),
            by.get("detail", ""), by.get("player", "")))
    io.open(os.path.join(EV, "_site_table.md"), "w", encoding="utf-8", newline="\n").write("\n".join(lines) + "\n")

    # search 阶段明细节
    out = []
    for key in order:
        sr = next((r for r in sites[key]["stages"] if r.get("stage") == "search"), None)
        if not sr:
            continue
        out.append("%-10s %-9s n=%-3s %-6sms | %s | %s" % (
            key, sr.get("status", ""), sr.get("list_count", 0), sr.get("duration_ms", 0),
            (sr.get("note") or "")[:60], sr.get("exception_type") or "-"))
    io.open(os.path.join(EV, "_search_stage.txt"), "w", encoding="utf-8", newline="\n").write("\n".join(out) + "\n")

    print("sites", total, "stages", len(recs))
    print("static", stat)
    print("stage counts", json.dumps(per_stage, ensure_ascii=False))


if __name__ == "__main__":
    main()
