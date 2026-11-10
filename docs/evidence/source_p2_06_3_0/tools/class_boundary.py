# -*- coding: utf-8 -*-
"""SOURCE-P2-06-3-0: B 类认证语义与 D/E 用途边界（只读，不输出 ext 原文）。

输出:
  docs/evidence/source_p2_06_3_0/b_class_auth.csv
  docs/evidence/source_p2_06_3_0/purpose_groups.md
"""
import csv
import io
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
EVID = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(EVID, "..", "..", ".."))

B_SITES = ["UC", "YpanSo", "BpanSo", "MDrive", "立播"]
CLOUD_MARKERS = ["Cloud-drive", "cloud", "quark", "aliyundrive", "115", "uc", "pan"]


def main():
    cfg = json.load(io.open(os.path.join(EVID, "sub_config_raw.json"), "r", encoding="utf-8"))
    sites = {s.get("key"): s for s in cfg.get("sites") or []}
    probe = list(csv.DictReader(io.open(os.path.join(EVID, "probe_sites.csv"), encoding="utf-8-sig")))
    probe_by = {r["site"]: r for r in probe}

    rows = []
    for key in B_SITES:
        s = sites.get(key) or {}
        ext = s.get("ext")
        ext_text = json.dumps(ext, ensure_ascii=False) if isinstance(ext, (dict, list)) else (ext or "")
        markers = [m for m in CLOUD_MARKERS if m.lower() in ext_text.lower()]
        p = probe_by.get(key) or {}
        rows.append({
            "siteKey": key,
            "name": s.get("name", ""),
            "api": s.get("api", ""),
            "searchable": s.get("searchable", 0),
            "quickSearch": s.get("quickSearch", 0),
            "ext_present": 1 if ext_text.strip() else 0,
            "ext_len": len(ext_text),
            "cloud_markers": "|".join(markers),
            "requires_login_hint": 1 if "cloud-drive" in ext_text.lower() else 0,
            "probe_home": p.get("home", ""),
            "probe_search": p.get("search", ""),
            "probe_detail": p.get("detail", ""),
            "probe_player": p.get("player", ""),
            "in_whitelist": 0,
        })
    with io.open(os.path.join(EVID, "b_class_auth.csv"), "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)

    # D/E 用途分组：按名称前缀与既有分类给出"用途"，不当作能力事实。
    merged = list(csv.DictReader(io.open(os.path.join(EVID, "site_matrix_merged.csv"), encoding="utf-8-sig")))
    groups = {}
    for r in merged:
        name = r["name"]
        cls = r["class_prev"]
        if any(k in name for k in ("直播", "看球", "回放", "一直播")):
            purpose = "直播/体育"
        elif any(k in name for k in ("音乐", "MV", "演唱会")):
            purpose = "音乐"
        elif "有声" in name:
            purpose = "有声"
        elif any(k in name for k in ("儿童", "少儿", "小学", "初中", "高中", "课堂", "急救", "教育")):
            purpose = "儿童/教育"
        elif "推送" in name:
            purpose = "推送"
        elif any(k in name for k in ("云盘", "四盘", "夸父", "嘟嘟", "盘搜")):
            purpose = "网盘搜索"
        elif any(k in name for k in ("磁力",)):
            purpose = "磁力/下载"
        elif any(k in name for k in ("片单", "预告")):
            purpose = "片单/预告"
        else:
            purpose = "普通影视点播"
        groups.setdefault(purpose, []).append("%s(%s,%s)" % (r["siteKey"], cls, r["health_state"]))

    md = ["# D/E 用途分组（只读推导）", "", "| 用途 | 站源（key,历史分类,健康度） |", "|---|---|"]
    for k in sorted(groups):
        md.append("| %s | %s |" % (k, "、".join(groups[k])))
    io.open(os.path.join(EVID, "purpose_groups.md"), "w", encoding="utf-8").write("\n".join(md) + "\n")
    print("b_class rows=%d purposes=%d" % (len(rows), len(groups)))


if __name__ == "__main__":
    main()
