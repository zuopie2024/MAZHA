# -*- coding: utf-8 -*-
"""SOURCE-P2-06-3-0: 生成 48 站最终状态表（PASS / PARTIAL / BLOCKED / NOT_TESTED）。

规则（只读，不猜测）:
  * 有今日定向证据（聚合搜索 2 关键词 / 详情回源 / 播放链）的站，按定向证据判定；
  * 否则按今日冷启动探针五阶段判定：home PASS|PARTIAL → PARTIAL（下游多为 8 s 预算超时）；
    home BLOCKED → BLOCKED；home FAIL → BLOCKED（上游不可用，等价不可达）；
    home NOT_TESTED → NOT_TESTED；
  * 该表只描述"当前能否作为普通影视聚合源"，不代表站源永久能力。

输出: docs/evidence/source_p2_06_3_0/site_status.csv / site_status.md
"""
import csv
import io
import os

HERE = os.path.dirname(os.path.abspath(__file__))
EVID = os.path.dirname(HERE)

# 今日定向证据（聚合 2 轮 + 详情 + 播放），键为 siteKey
TARGET = {
    "玩偶": ("PARTIAL", "聚合 kw1 命中 n=1/494ms、kw2 命中 n=1/436ms；详情 /voddetail/134272.html 459B ok；搜索与详情 PASS；播放链依赖夸克授权，未确认 → 起播 BLOCKED",
             "round1_black_clover.log, round2_jiaolong.log, detail_open.log"),
    "视界": ("PARTIAL", "聚合 kw1 命中 n=1/587ms、kw2 空；详情 vod=94088 65327B ok；player 返回 m3u8 URL 但 PLAYER init Source error（未起播）",
             "round1_black_clover.log, round2_jiaolong.log, detail_shijie.log, player_shijie.log"),
    "光影": ("PARTIAL", "聚合 kw1 空/2382ms、kw2 命中 n=1/2286ms；详情 vod=148963 1725B ok；player 返回 m3u8 代理 URL 但 PLAYER init Source error（未起播）",
             "round1_black_clover.log, round2_jiaolong.log, detail_guangying.log, player_guangying.log"),
    "奶酪": ("PARTIAL", "聚合 kw1 空/441ms、kw2 空/268ms；详情与播放无 vodId 可回源 → NOT_TESTED",
             "round1_black_clover.log, round2_jiaolong.log, probe_p2_06_3_0.log"),
    "Dm84": ("PARTIAL", "聚合 kw1 命中 n=1/747ms、kw2 空/832ms；另有 2.1 详情 6287.html + mp4 直链起播成功证据；今日探针 home 8 s 超时",
             "round1_black_clover.log, round2_jiaolong.log, docs/evidence/source_p2_06_2_1/round_playback_dm84.log"),
    "海绵": ("PARTIAL", "聚合 kw1 空/1172ms、kw2 空/711ms；探针 home/category PASS、search PARTIAL、detail PASS、player PARTIAL",
             "round1_black_clover.log, round2_jiaolong.log, probe_sites.csv"),
    "UC": ("BLOCKED", "探针 home BLOCKED（8 s 预算超时）；ext 含 Cloud-drive 认证标记；不在白名单",
           "probe_sites.csv, b_class_auth.csv"),
    "YpanSo": ("BLOCKED", "探针 home PARTIAL、category PARTIAL；ext 含 Cloud-drive；未登录无法进入搜索；不在白名单",
               "probe_sites.csv, b_class_auth.csv"),
    "BpanSo": ("BLOCKED", "探针 home PARTIAL、category PARTIAL；ext 含 Cloud-drive；不在白名单",
               "probe_sites.csv, b_class_auth.csv"),
    "MDrive": ("BLOCKED", "探针 home BLOCKED；ext 含 Cloud-drive；不在白名单",
               "probe_sites.csv, b_class_auth.csv"),
    "立播": ("BLOCKED", "探针 home BLOCKED（8 s 预算超时）；ext 含 Cloud-drive；不在白名单",
             "probe_sites.csv, b_class_auth.csv"),
    "比特": ("PARTIAL", "探针 home PARTIAL → 下游未执行；不在白名单，无单站搜索入口",
             "probe_sites.csv"),
    "荐片": ("PARTIAL", "探针 home PASS、category FAIL → search 未执行；不在白名单",
             "probe_sites.csv"),
    "风云": ("BLOCKED", "探针 home BLOCKED", "probe_sites.csv"),
    "糯米": ("NOT_TESTED", "探针整站 NOT_TESTED（类加载失败历史），本轮同样未测", "probe_sites.csv"),
    "新6V": ("PARTIAL", "质量隔离（搜索 ArrayIndexOutOfBounds 历史）；探针 home/category PASS、search FAIL", "probe_sites.csv"),
    "AiDj": ("PARTIAL", "质量隔离（搜索空响应历史）；探针 home/category PASS、search FAIL", "probe_sites.csv"),
}


def rule_status(home):
    if home == "PASS":
        return "PARTIAL", "探针 home PASS；下游阶段受 8 s 预算与站源结构限制，未形成完整详情/播放证据"
    if home == "PARTIAL":
        return "PARTIAL", "探针 home PARTIAL（首页只返回部分结构），下游未执行"
    if home == "BLOCKED":
        return "BLOCKED", "探针 home BLOCKED（8 s 预算内无响应；R3 已证明 8 s 超时≠站源死亡）"
    if home == "FAIL":
        return "BLOCKED", "探针 home FAIL（上游异常/无数据）"
    return "NOT_TESTED", "探针未产出结论"


def main():
    probe = list(csv.DictReader(io.open(os.path.join(EVID, "probe_sites.csv"), encoding="utf-8-sig")))
    merged = {r["siteKey"]: r for r in csv.DictReader(
        io.open(os.path.join(EVID, "site_matrix_merged.csv"), encoding="utf-8-sig"))}
    rows = []
    for p in probe:
        key = p["site"]
        m = merged.get(key, {})
        if key in TARGET:
            status, reason, ev = TARGET[key]
        else:
            status, reason = rule_status(p.get("home", ""))
            ev = "probe_sites.csv"
        rows.append({
            "siteKey": key,
            "name": p.get("name", ""),
            "type": m.get("type", ""),
            "api": m.get("api", ""),
            "searchable": m.get("searchable", ""),
            "quickSearch": m.get("quickSearch", ""),
            "ext_present": m.get("ext_present", ""),
            "class_prev": m.get("class_prev", ""),
            "health_state": m.get("health_state", ""),
            "probe_home": p.get("home", ""),
            "probe_search": p.get("search", ""),
            "probe_detail": p.get("detail", ""),
            "probe_player": p.get("player", ""),
            "status": status,
            "reason": reason,
            "evidence": ev,
        })
    with io.open(os.path.join(EVID, "site_status.csv"), "w", encoding="utf-8-sig", newline="") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)

    md = ["| # | siteKey | name | class | health | probe(h/c/s/d/p) | status | reason |",
          "|---|---|---|---|---|---|---|---|"]
    for i, r in enumerate(rows, 1):
        seq = "/".join([r["probe_home"] or "-", r["probe_search"] or "-", r["probe_detail"] or "-", r["probe_player"] or "-"])
        md.append("| %d | %s | %s | %s | %s | %s | **%s** | %s |" % (
            i, r["siteKey"], r["name"], r["class_prev"], r["health_state"], seq, r["status"], r["reason"]))
    io.open(os.path.join(EVID, "site_status.md"), "w", encoding="utf-8").write("\n".join(md) + "\n")

    counts = {}
    for r in rows:
        counts[r["status"]] = counts.get(r["status"], 0) + 1
    print("sites=%d %s" % (len(rows), counts))


if __name__ == "__main__":
    main()

