import re, io
def names(path):
    out=[]
    for line in io.open(path, encoding="utf-8", errors="replace"):
        if "[E]" not in line: continue
        m = re.match(r"\d\d:\d\d \+\d+ -\d+: (.+?) \[E\]", line.strip())
        if not m: continue
        s = m.group(1)
        # 归一化：去掉项目根目录，只留 test/xxx.dart: 用例名
        idx = s.find("/test/")
        if idx >= 0:
            s = s[idx+1:]
        elif s.startswith("loading "):
            j = s.find("/test/")
            s = "LOADFAIL " + (s[j+1:] if j>=0 else s)
        out.append(s)
    seen=set(); uniq=[]
    for s in out:
        if s not in seen:
            seen.add(s); uniq.append(s)
    return uniq

cur = names(r"C:\pt\p0\full_test_20261203_1420.txt")
base = names(r"C:\pt\p0\full_test_baseline_f77f7cc_20261203.txt")
sc, sb = set(cur), set(base)
print("current:", len(cur), "baseline:", len(base))
print("identical set:", sc == sb)
print("only-in-current:", len(sc-sb))
for s in sorted(sc-sb): print("  +", s)
print("only-in-baseline:", len(sb-sc))
for s in sorted(sb-sc): print("  -", s)

# 按测试文件聚合
from collections import Counter
print("\nby file (current):")
for k,v in sorted(Counter(s.split(":")[0] for s in cur).items()): print(f"  {k}: {v}")
