# SOURCE-P2-10 证据目录

本目录只包含探针校准（P2-10）的验证证据，均为最终一轮真机采集或本地脚本输出。

| 文件 | 说明 |
| --- | --- |
| `p10_baseline.txt` | 起始 HEAD、祖先计数、基线/最终 APK 大小与 SHA256、设备型号与装机时间（其中的 32+ hex 仅 APK 哈希） |
| `p10_selftest.txt` | `ProbeAnalysisSelfTest` 运行输出（`all 92 assertions passed`） |
| `p10_probe.log` | 最终一轮冷启动探针日志，含 `PROBE_RECHECK` 与 `PROBE_CONSISTENCY` |
| `p10_probe_sites.csv` | 48 站阶段状态与本轮 note（`kw=…;hits=…;ms=…;st=…`） |
| `p10_recheck.txt` | 阶段分布 + 静默重探对照表 |
| `p10_probe_parsed.txt` | 解析明细 |
| `p10_consistency.txt` | P2-09 336 vs 报告 338 的逐项核对 |
| `p10_redaction_report.txt` | 脱敏计数 |

## 复现探针

```powershell
adb shell am force-stop com.m3catvod
adb shell logcat -c
adb shell am start -n com.m3catvod/.MainActivity
Start-Sleep -Seconds 360
adb shell logcat -d -s M3CatVod:V > p10_probe.log
```

日志需先脱敏再入库：URL 只保留 `host`、`fid/pwdId/pwd/passcode/sign/token/dis_k/dis_t/expires` 值替换为 `<redacted>`、32 位以上 hex 替换为 `<hex>`。
设备原始日志不入库。

## 关键口径

- 记录级探针数 = 站源数 × 7 阶段 = 336；`PROBE_SUMMARY` 与两条普通日志不计入。
- `SOFT_TIMEOUT` / `BUSY` / `BLOCKED` 都不代表「站源不支持」。
- `PLAY_URL_RETURNED` 只代表拿到播放地址，不代表起播；起播证据必须来自 Media3 的 `player_initialized` 与画面。
