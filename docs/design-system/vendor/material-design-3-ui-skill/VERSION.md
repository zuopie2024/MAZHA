# Vendored Skill — material-design-3-ui-skill

| 项 | 值 |
|---|---|
| 上游仓库 | https://github.com/skydashnet/material-design-3-ui-skill |
| 版本 | v1.1.1（CHANGELOG 记录日期 2026-10-01） |
| commit | `82783f76de4a5b08a60421cae935cf8de7ca1ee8`（`chore(release): prepare v1.1.1`，2026-10-01 01:39:59 +0700） |
| 许可证 | MIT（正文见同目录 `LICENSE`） |
| 拉取方式 | `git clone --depth 1`，2026-11-26 于本机执行 |
| 收录范围 | `SKILL.md`、`references/*.md`（13 篇）、`LICENSE`、`CHANGELOG.md`、`skill-files.txt` |
| 未收录 | `install.sh` / `install.ps1`（面向 Claude Code 等目录结构，本环境未验证其安装流程）；`tests/`（上游校验脚本依赖完整仓库布局，vendored 子集必然不通过）；上游 `README.md`（内容与 `SKILL.md` 重复，不重复收录） |

## 文件校验（SHA256）

```text
823D37DA63FBCAB0D94B7FBFC3B205045AFC5918158BDF2A2D52CF8063FF4FFA  SKILL.md
0980216613327CC8E873110EEBEB8B507AE3C6622F63FA7D564573C7A2813A58  skill-files.txt
27F3EB4622E868ED03C74DDD5A78F3B790D87ED5C9C77E00CC3BE4A704614389  LICENSE
5377350189386332C018B7B5A40CFC2C2C5F114452308A8860F84056CFD4CF9B  CHANGELOG.md
8207DEA6B59D90415BC12C6855255FB3922AFC5DD781597B0FA0F87F42413AB6  references/accessibility.md
0D6E24B27B692FD5DB69E527070770F95DD64D9181BBD3D5037A6BB9DE8092D3  references/adaptive-design.md
951481F9460C3F80477CC625348FF6F678B8AB5133A665001E6C80D66C7270B2  references/anti-patterns.md
72AF9048E3EC2188E3E414679AEC76EBA587A1FD88A7E6468267570A6A717ED5  references/color-system.md
0F67CCC3772AD61B7962C83C75097742D8BC0F77A0EC79B9537DDB7B15393BC6  references/component-selection.md
FDBAFD105885DF3CD29D2C3D0F39D2A38C7BC62DCE233A00EC4B2CB0E13B6634  references/feedback-and-overlays.md
D4291B1A84BF88388055630C0EDBE0C28EAA161035180860B3B3101E5DCA76B1  references/forms-and-input.md
309C7711DE848BF95A3572D01DD652AB6C33F6B97B23B77F71DF14E2485256A7  references/m3-expressive.md
E83A7623BEFB42222140F99E605BBAF9969A5B2E429FD07BFCD60679F7373711  references/motion.md
28BF72F8B3682C7784C91A54D9D5DB359725D55483F8FE6A753092C14D4EE0D3  references/navigation.md
C96406294432944E9E2A8695268C532B631F99187041A47B6A957CDAA5CD2BCA  references/shape-and-elevation.md
97300F156D8098C988B1A1980EA676E2CBA138624158623A0A16C29D6CB6F3A1  references/spacing-and-layout.md
B5FA69484B071F4C119BB119C84EAE62B2DD3B0CAB269FD9345EC5514AFA95A6  references/typography.md
```

## 更新方式

```bash
git clone --depth 1 https://github.com/skydashnet/material-design-3-ui-skill /tmp/md3skill
cp /tmp/md3skill/SKILL.md /tmp/md3skill/LICENSE /tmp/md3skill/CHANGELOG.md /tmp/md3skill/skill-files.txt \
   docs/design-system/vendor/material-design-3-ui-skill/
cp -r /tmp/md3skill/references docs/design-system/vendor/material-design-3-ui-skill/
# 更新本文件中的版本号、commit 与 SHA256 清单
```

更新后必须重新核对 `MAZHA_M3_ADAPTATION.md` 的偏离登记是否仍然成立。
