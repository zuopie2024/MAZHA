#!/usr/bin/env python3
"""SOURCE-P2-05-R3 核查 A：质量隔离名单是否绑定稳定身份（siteKey）。

只读脚本。输入：订阅 JSON（工作区现有 `_sub_new.clean.json`）+ 代码常量；
输出：
  quality_isolation_identity.csv  —— 隔离名单 key 与配置里同名/同 key 站点的对照
  identity_stats.txt              —— key 唯一性、name 唯一性、key≠name 的站点清单
"""
from __future__ import annotations

import json
from collections import Counter
from pathlib import Path

WORK = Path(r"D:\Programs\DeepSeek Harness\ANDMD3")
SUB = WORK / "_sub_new.clean.json"
EV = Path(__file__).resolve().parents[1]


def load_sites() -> list[dict]:
    raw = SUB.read_text(encoding="utf-8")
    data = json.loads(raw)
    return data.get("sites", [])


def main() -> None:
    sites = load_sites()
    keys = [s.get("key", "") for s in sites]
    names = [s.get("name", "") for s in sites]
    key_dup = {k: c for k, c in Counter(keys).items() if c > 1}
    name_dup = {n: c for n, c in Counter(names).items() if c > 1}

    isolated = ["新6V", "AiDj"]
    rows: list[str] = []
    rows.append("isolated_token,role,matched_key,matched_name,site_type,api,searchable,note")
    for token in isolated:
        by_key = [s for s in sites if s.get("key") == token]
        by_name = [s for s in sites if s.get("name") == token]
        if by_key:
            for s in by_key:
                rows.append(
                    f"{token},key_hit,{s.get('key')},{s.get('name')},{s.get('type')},"
                    f"{s.get('api')},{s.get('searchable')},key 与隔离名单一致"
                )
        if by_name and not by_key:
            for s in by_name:
                rows.append(
                    f"{token},name_only,{s.get('key')},{s.get('name')},{s.get('type')},"
                    f"{s.get('api')},{s.get('searchable')},仅显示名命中——若按名称匹配会误伤"
                )
        if not by_key and not by_name:
            rows.append(f"{token},none,,, , , ,配置中不存在该 key 或该名称")

    # 哪些站点的 key 与 name 不同（改名/别名风险面）
    differ = [(s.get("key"), s.get("name"), s.get("type")) for s in sites
              if s.get("key") and s.get("name") and s.get("key") != s.get("name")]

    out = EV / "quality_isolation_identity.csv"
    out.write_text("\n".join(rows) + "\n", encoding="utf-8")

    stats = [
        f"subscription: {SUB.name}",
        f"sites total: {len(sites)}",
        f"unique keys: {len(set(keys))}  duplicate keys: {key_dup or 'none'}",
        f"unique names: {len(set(names))}  duplicate names: {name_dup or 'none'}",
        f"sites whose key != name: {len(differ)}",
        *[f"  key={k!r} name={n!r} type={t}" for k, n, t in differ],
        "",
        "isolated tokens checked: " + ", ".join(isolated),
    ]
    (EV / "identity_stats.txt").write_text("\n".join(stats) + "\n", encoding="utf-8")
    print("\n".join(stats))
    print()
    print("\n".join(rows))


if __name__ == "__main__":
    main()
