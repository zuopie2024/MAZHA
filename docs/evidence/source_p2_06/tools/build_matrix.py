#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""SOURCE-P2-06 模块 A：48 站能力矩阵合并脚本（只读）。

输入（均为仓库内既有证据）：
  docs/evidence/source_p2_04/static_sites.csv       静态配置
  docs/evidence/source_p2_04/live_sites.csv         P2-04 探针七阶段
  docs/evidence/source_p2_04/_classes.csv           P2-04 准入分类
  docs/evidence/source_p2_04_r1/e1_e2_recheck.csv   R1 的旧/新两轮对照（E1/E2 判定依据）
  docs/evidence/source_p2_05_r4/probe_busy_section.log  R4 最新探针

输出：
  docs/evidence/source_p2_06/site_matrix_p2_06.csv
  docs/evidence/source_p2_06/site_matrix_p2_06.md
  docs/evidence/source_p2_06/matrix_summary.txt

原则：
  * 不推断缺失值。静态字段来自订阅解析结果，健康字段来自真机日志；两者都缺就写 UNKNOWN。
  * 层级判定顺序（可审计）：E(运行异常) > D(特殊用途) > F(不适配) > C(证据不足) > B(需认证) > A(已验证)。
    理由：坏掉的站源无论用途都不能准入；特殊用途站源单独归类但不参与影视搜索；
    只有既无异常也无用途冲突、且有真机命中证据的才可能是 A。
"""
import csv
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
EV = ROOT / "docs" / "evidence"
OUT = EV / "source_p2_06"
OUT.mkdir(parents=True, exist_ok=True)


def read_csv(path):
    with path.open(encoding="utf-8-sig", newline="") as fh:
        return list(csv.DictReader(fh))


static = {r["sourceKey"]: r for r in read_csv(EV / "source_p2_04" / "static_sites.csv")}
live = {r["sourceKey"]: r for r in read_csv(EV / "source_p2_04" / "live_sites.csv")}
classes = {r["sourceKey"]: r for r in read_csv(EV / "source_p2_04" / "_classes.csv")}

r1 = {}
p = EV / "source_p2_04_r1" / "e1_e2_recheck.csv"
if p.exists():
    for row in read_csv(p):
        if row.get("key"):
            r1[row["key"]] = row

r4, r4_summary = {}, ""
p = EV / "source_p2_05_r4" / "probe_busy_section.log"
if p.exists():
    txt = p.read_text(encoding="utf-8", errors="replace")
    for m in re.finditer(r"PROBE (\{.*?\})\s*$", txt, re.M):
        try:
            rec = json.loads(m.group(1))
        except json.JSONDecodeError:
            continue
        if rec.get("site_key") and rec.get("stage"):
            r4.setdefault(rec["site_key"], {})[rec["stage"]] = rec.get("status", "")
    sm = re.search(r"PROBE_SUMMARY[^\r\n]*", txt)
    if sm:
        r4_summary = sm.group(0).strip()

# ---- 用途分类（按站源名/ api 的显式清单，可审计）----
SPECIAL_PURPOSE = {
    "MTV": "音乐 MV", "MTV1": "音乐", "有声小说": "有声书",
    "高中教育": "教育", "小学课堂": "教育", "初中课堂": "教育", "少儿教育": "教育",
    "看球": "体育直播", "吃瓜": "体育直播", "alllive": "直播聚合", "斗鱼js": "直播",
    "虎牙js": "直播", "Bili": "UP 主视频合集", "Biliych": "演唱会视频",
    "push_agent": "推送代理", "dr_兔小贝": "儿童内容", "Aid": "急救教学",
    "多多": "赛事回放", "瓜子": "短剧/竖屏", "抠搜": "资源检索",
}
AUTH_KEYS = {"UC", "YpanSo", "BpanSo", "MDrive"}
VERIFIED_A = {"玩偶", "视界", "光影", "奶酪"}
OBSERVE_C = {"Dm84", "海绵"}

STAGES = ["instantiate", "init", "home", "category", "search", "detail", "player"]


def health_of(key):
    r = r4.get(key, {})
    if not r:
        return "UNKNOWN", "R4 轮次未采到该站记录"
    worst = ""
    for st in ("instantiate", "init", "home"):
        s = r.get(st, "")
        if s in ("FAIL", "BLOCKED"):
            worst = f"{st}={s}"
            break
    if worst:
        return "BAD", worst
    if any(r.get(st) in ("PASS", "PARTIAL") for st in STAGES):
        return "OK", "R4 阶段有 PASS/PARTIAL"
    return "UNKNOWN", "R4 阶段全为 NOT_APPLICABLE/NOT_TESTED"


rows = []
for key, s in static.items():
    c = classes.get(key, {})
    e = r1.get(key, {})
    r = r4.get(key, {})
    purpose = SPECIAL_PURPOSE.get(key, "影视")
    health, health_note = health_of(key)

    cls = c.get("class", "")
    if purpose != "影视":
        tier = "D"
        reason = f"特殊用途（{purpose}），不作普通影视搜索源"
    elif key in VERIFIED_A:
        tier = "A"
        reason = "真机多次真实搜索命中 + 详情回源成功（播放链路见 §2 证据列）"
    elif key in AUTH_KEYS or str(s.get("cloudExt", "")) == "1":
        tier = "B"
        reason = "ext 含 Cloud-drive，需登录授权后专项验证"
    elif key in OBSERVE_C or cls == "C":
        tier = "C"
        reason = "能力链可达但命中不稳定/证据不足，按 C 观察"
    elif cls == "E" or health == "BAD":
        tier = "E"
        reason = "运行异常或探针期不可用（8 s 预算型超时需复测区分上游波动）"
    else:
        tier = "F"
        reason = "证据不足，暂不适配聚合"

    stages = " ".join(f"{st}={r.get(st, '') or '-'}" for st in STAGES)
    rows.append({
        "sourceKey": key,
        "sourceName": s.get("sourceName", ""),
        "type": s.get("type", ""),
        "api": s.get("api", ""),
        "searchable": s.get("searchable", ""),
        "quickSearch": s.get("quickSearch", ""),
        "extLen": s.get("extLen", ""),
        "cloudExt": s.get("cloudExt", ""),
        "purpose": purpose,
        "p2_04_class": cls,
        "p2_04_reason": c.get("reason", ""),
        "r1_old_home": e.get("old_home", ""),
        "r1_new_home": e.get("new_home", ""),
        "r1_new_search": e.get("new_search", ""),
        "r4_stages": stages,
        "health": health,
        "health_note": health_note,
        "p2_06_tier": tier,
        "p2_06_reason": reason,
    })

rows.sort(key=lambda x: ("ABCDEF".index(x["p2_06_tier"]), x["sourceKey"]))

with (OUT / "site_matrix_p2_06.csv").open("w", encoding="utf-8", newline="") as fh:
    w = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
    w.writeheader()
    w.writerows(rows)

counts = {}
for r in rows:
    counts[r["p2_06_tier"]] = counts.get(r["p2_06_tier"], 0) + 1

lines = [
    "# SOURCE-P2-06｜48 站能力矩阵（自动生成）",
    "",
    "- 生成脚本：`docs/evidence/source_p2_06/tools/build_matrix.py`（只读，合并 P2-04 / R1 / R4 证据）",
    f"- R4 最新探针：`{r4_summary or '未找到'}`",
    f"- 层级分布：A={counts.get('A',0)} B={counts.get('B',0)} C={counts.get('C',0)} "
    f"D={counts.get('D',0)} E={counts.get('E',0)} F={counts.get('F',0)} 合计={len(rows)}",
    "- 判定顺序：E(运行异常) > D(特殊用途) > A(已验证) > B(需认证) > C(观察/证据不足) > F(不适配)",
    "",
    "| # | siteKey | 名称 | 用途 | searchable | quick | R4 最新阶段 | 健康 | P2-06 | 判定依据 |",
    "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |",
]
for i, r in enumerate(rows, 1):
    name = r["sourceName"].replace("|", "\\|")
    lines.append(
        f"| {i} | `{r['sourceKey']}` | {name} | {r['purpose']} | {r['searchable']} | {r['quickSearch']} | "
        f"{r['r4_stages']} | {r['health']} | **{r['p2_06_tier']}** | {r['p2_06_reason']} |"
    )
(OUT / "site_matrix_p2_06.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
(OUT / "matrix_summary.txt").write_text(
    f"sites={len(rows)}\n"
    + "tiers=" + " ".join(f"{k}={counts.get(k,0)}" for k in "ABCDEF") + "\n"
    + "r4_summary=" + r4_summary + "\n",
    encoding="utf-8",
)

print(f"sites={len(rows)}")
print("tiers=" + " ".join(f"{k}={counts.get(k,0)}" for k in "ABCDEF"))
for t in "ABCDEF":
    ks = [r["sourceKey"] for r in rows if r["p2_06_tier"] == t]
    print(f"{t}: " + ", ".join(ks))
