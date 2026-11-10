# -*- coding: utf-8 -*-
"""SOURCE-P2-04 阶段 1：从当前生效订阅导出 48 站静态能力表（只读）。

输入：工作区已保存的订阅解析结果（`_sub2.clean.json`）。
输出：`docs/evidence/source_p2_04/static_sites.csv` 与同目录的 `static_summary.txt`。
不写入任何站源声明、ext 原文；ext 仅记录"是否有 / 字节数"。
"""
import csv
import io
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
EVID = os.path.dirname(HERE)          # docs/evidence/source_p2_04
ROOT = os.path.abspath(os.path.join(EVID, "..", "..", ".."))


def fnv1a32(text):
    h = 0x811C9DC5
    for ch in text:
        h ^= ord(ch)
        h = (h * 0x01000193) & 0xFFFFFFFF
    return "%08x" % h


def main(path):
    with io.open(path, "r", encoding="utf-8") as f:
        cfg = json.load(f)
    sites = cfg.get("sites") or []
    buf = []
    rows = []
    for s in sites:
        key = s.get("key") or ""
        api = s.get("api") or ""
        searchable = s.get("searchable", 0)
        buf.append("%s|%s|%s;" % (key, api, searchable))
        ext = s.get("ext")
        if isinstance(ext, str):
            ext_len = len(ext)
        elif ext is None:
            ext_len = 0
        else:
            ext_len = len(json.dumps(ext, ensure_ascii=False))
        if api.startswith("csp_"):
            kind = "Java(spider)"
        elif api.endswith(".js") or api.startswith("js") or api.startswith("http"):
            kind = "JS(drpy)"
        else:
            kind = "other"
        rows.append({
            "sourceKey": key,
            "sourceName": s.get("name") or "",
            "type": s.get("type", ""),
            "api": api,
            "spiderKind": kind,
            "spiderClass": api,
            "searchable": searchable,
            "quickSearch": s.get("quickSearch", 0),
            "filterable": s.get("filterable", 0),
            "extLen": ext_len,
            "extRequiredGuessed": 1 if ext_len > 0 else 0,
            "playerType": s.get("playerType", ""),
        })
    version = fnv1a32("".join(buf))
    out_csv = os.path.join(EVID, "static_sites.csv")
    with io.open(out_csv, "w", encoding="utf-8", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        writer.writeheader()
        writer.writerows(rows)
    searchable = sum(1 for r in rows if str(r["searchable"]) == "1")
    quick = sum(1 for r in rows if str(r["quickSearch"]) == "1")
    java = sum(1 for r in rows if r["spiderKind"].startswith("Java"))
    js = sum(1 for r in rows if r["spiderKind"].startswith("JS"))
    ext = sum(1 for r in rows if r["extLen"] > 0)
    summary = [
        "sites=%d" % len(rows),
        "configVersion=%s" % version,
        "searchable=1: %d" % searchable,
        "searchable=0: %d" % (len(rows) - searchable),
        "quickSearch=1: %d" % quick,
        "java_spider: %d" % java,
        "js_spider: %d" % js,
        "with_ext: %d" % ext,
        "no_ext: %d" % (len(rows) - ext),
    ]
    with io.open(os.path.join(EVID, "static_summary.txt"), "w", encoding="utf-8") as f:
        f.write("\n".join(summary) + "\n")
    print("\n".join(summary))
    print("csv:", out_csv)


if __name__ == "__main__":
    src = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "_sub2.clean.json")
    main(src)
