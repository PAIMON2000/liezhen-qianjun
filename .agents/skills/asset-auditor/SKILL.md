---
name: asset-auditor
description: 《列阵千军》运行素材、动态图集、音频、图鉴及 Web 资源审查，用于核实实际版本、动态引用、缺失资源、包体范围、重复资产与可逆清理。
---

# 资源审查

在含 `project.godot` 的工程根目录实施。按[美术公共生产规范](../art-production/SKILL.md)检查适用的源稿、导出与任务证据，按[美术整体标准](../art-director/SKILL.md)判断画面是否与当前项目一致。

## 静态盘点

- 先用 git status -sb 确认本地修改，对 `src/`、`skins/`、`data/`、`audio/` 中的资源记录相对路径、格式、尺寸或时长、SHA-256、导入信息与许可。生成清单时保留对照基线和本轮结果。
- 搜索 GDScript、场景、配置及资源路径，沿 preload、load、Image.load、字符串拼接、图集选择、目录枚举、备用资源、测试和映射逻辑追踪真实调用。字面搜索没有命中仍要核对动态引用。相同哈希只代表内容相同。
- 从 `tools/web/build.py` 的显式清单与文件遍历逻辑推导实际运行资产范围，检查新增 GDScript、图像、JSON 和音频均被覆盖。检查多余制作稿、本地记录和无许可的素材没有混入。

## 动态与图集依赖

- 单位按 `data/campaign.json`、`src/pixel_units.gd`、`src/unit_frames.gd` 追踪阵营行号、主客场、帧序、预览缩图及实际播放。至少核对首末编号、待机、备用及动态拼接行。
- 旗帜从 `src/war_room.gd` 的 standard、banner_image 追踪图集单元。查房间、图鉴、主客场、战役共用关系。图鉴及国策查 `src/unit_book.gd`、`src/policy_art.gd` 和 `src/policy_cards.gd`。
- 地图资产从 `src/field_features.gd`、`skins/oak_trial.gd` 和实际皮肤入口追到房屋、植被、图集、缓存与场景。特效查 `src/oak_fx.gd`、`src/projectile_fx.gd` 和 `src/battle_feedback.gd`。音频查 `src/game_sound.gd`、`src/battle_audio.gd` 与运行时桥接，记录实际音源、文件和授权。
- 检查图像和图集解码尺寸、透明边、实际扇出和主客映射。仅验证文件存在不足以判断所有动作已正确显示。生成实际发行包时检查包内文件、解码及启动。

## 可逆清理与验收

发现错误版本或缺失资源时，记录引用位置、影响范围、替代证据与复验条件。清理只针对确认无依赖的冗余副本，先核对原件、哈希、依赖、Git 修改和恢复方案。遇到符号链接、在制文件、唯一原稿或引用不明时保留原位，等待证据。移除资源前分别验证直接和动态引用、导入源文件及构建清单。

清理后复查所有相关调用入口，按需执行无头回归和构建。角色视觉查 [unit-production](../unit-production/SKILL.md)，UI 查 [mist-ui](../mist-ui/SKILL.md)，特效查 [pixel-vfx](../pixel-vfx/SKILL.md)。报告静态盘点、引擎测试、平台运行所覆盖的范围。
