# -*- coding: utf-8 -*-
"""SOURCE-P2-06-3-0: 只读合并 48 站能力矩阵（当前订阅）+ 历史分类 + 设备健康度。

输入（全部只读）:
  docs/evidence/source_p2_06_3_0/site_matrix_p2_06_3_0.csv   # 由 config_probe.dart 生成
  docs/evidence/source_p2_06_3_0/health_state.json           # 设备 prefs 解出的健康度
  docs/evidence/source_p2_06/site_matrix_p2_06.csv           # P2-06 规划期分类（历史，不当作当前事实）
输出:
  docs/evidence/source_p2_06_3_0/site_matrix_merged.csv
  docs/evidence/source_p2_06_3_0/matrix_summary.txt
"""
import csv
import io
import json
import os
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
EVID = os.path.dirname(HERE)
ROOT = os.path.abspath(os.path.join(EVID, "..", "..", ".."))


def read_csv(path):
    with io.open(path, "r", encoding="utf-8-sig") as f:
        return list(csv.DictReader(f))


def main():
    rows = read_csv(os.path.join(EVID, "site_matrix_p2_06_3_0.csv"))
    prev_path = os.path.join(ROOT, "docs", "evidence", "source_p2_06", "site_matrix_p2_06.csv")
    prev = {}
    if os.path.exists(prev_path):
        for r in read_csv(prev_path):
            prev[(r.get("sourceKey") or r.get("siteKey") or "").strip()] = r
    health = {}
    hp = os.path.join(EVID, "health_state.json")
    if os.path.exists(hp):
        with io.open(hp, "r", encoding="utf-8") as f:
            health = json.load(f)

    quality_isolated = {"新6V", "AiDj"}
    out = []
    for r in rows:
        key = r["siteKey"]
        auto = (health.get("auto") or {}).get(key) or {}
        man = (health.get("manual") or {}).get(key) or {}
        p = prev.get(key) or {}
        out.append({
            "idx": r["idx"],
            "siteKey": key,
            "name": r["name"],
            "type": r["type"],
            "api": r["api"],
            "searchable": r["searchable"],
            "quickSearch": r["quickSearch"],
            "filterable": r["filterable"],
            "ext_present": r["ext_present"],
            "ext_len": r["ext_len"],
            "json_ext": r["has_json_ext"],
            "api_shared": r["api_shared"],
            "class_prev": p.get("p2_06_tier") or p.get("p2_04_class") or "",
            "prev_purpose": p.get("purpose") or "",
            "health_state": auto.get("st") or "no_record",
            "health_reason": auto.get("rs") or "",
            "health_kw": len(auto.get("kw") or []),
            "manual_isolated": 1 if man else 0,
            "manual_reason": man.get("r") or "",
            "quality_isolated": 1 if key in quality_isolated else 0,
        })

    out_path = os.path.join(EVID, "site_matrix_merged.csv")
    with io.open(out_path, "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(out[0].keys()))
        w.writeheader()
        w.writerows(out)

    summary = []
    summary.append("sites=%d" % len(out))
    summary.append("searchable=%d quick=%d filter=%d ext=%d json_ext=%d" % (
        sum(1 for r in out if r["searchable"] == "1"),
        sum(1 for r in out if r["quickSearch"] == "1"),
        sum(1 for r in out if r["filterable"] == "1"),
        sum(1 for r in out if r["ext_present"] == "1"),
        sum(1 for r in out if r["json_ext"] == "1"),
    ))
    summary.append("by_type=%s" % dict(sorted(Counter(r["type"] for r in out).items())))
    summary.append("prev_class=%s" % dict(sorted(Counter(r["class_prev"] for r in out).items())))
    summary.append("health=%s" % dict(sorted(Counter(r["health_state"] for r in out).items())))
    summary.append("health_records=%d manual=%d quality_isolated=%d" % (
        sum(1 for r in out if r["health_state"] != "no_record"),
        sum(int(r["manual_isolated"]) for r in out),
        sum(int(r["quality_isolated"]) for r in out),
    ))
    summary.append("api_shared_sites=%d" % sum(1 for r in out if r["api_shared"] != "1"))
    text = "\n".join(summary) + "\n"
    with io.open(os.path.join(EVID, "matrix_summary.txt"), "w", encoding="utf-8") as f:
        f.write(text)
    print(text)


if __name__ == "__main__":
    main()

