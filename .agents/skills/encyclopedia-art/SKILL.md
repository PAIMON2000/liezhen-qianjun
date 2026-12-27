---
name: encyclopedia-art
description: 为《列阵千军》制作及验收兵种图鉴、国策卡面、奇观、国策建筑和展示素材，统一图鉴、选牌、布阵及游戏中的实体、图标和尺度。
---

# 图鉴与国策展示

执行[美术公共生产规范](../art-production/SKILL.md)。展示图把同一个实体放入不同内容空间，保证玩家理解身份、功能、尺度和状态。核对 [unit-production](../unit-production/SKILL.md) 的人物、脚点及动作，[battlefield-art](../battlefield-art/SKILL.md) 的建筑和地物，[mist-ui](../mist-ui/SKILL.md) 与 [legion-ui-ux](../legion-ui-ux/SKILL.md) 的框架和交互，以及 [pixel-vfx](../pixel-vfx/SKILL.md) 的动态反馈。

## 复用正式来源

先列实体、道具、阵营标志和背景四类资产来源。查 `data/campaign.json`、`src/pixel_units.gd`、`src/unit_frames.gd`、`src/policy_art.gd`、`src/policy_actors.gd`、`src/policy_sites.gd`、`src/policy_field.gd`、`src/unit_book.gd` 和 `src/policy_cards.gd`。记录与图集行列、帧序、原始尺寸、锚点、版本及授权的对应关系。源稿更改后重新生成或核对展示。优先引用正式素材。缺失实体按各专业流程制作。

- 实体展示（士兵、战象、车、城墙、箭塔等）用同一正式单位或建筑源。图鉴按透明边界等比适配，战场按实际占地与脚点投影，卡面保持该实体同样的比例。
- 概念图标（经济、技能、属性、天气）可以单独设计。清楚表达机制，避免与游戏中的实际可选或有碰撞实体混淆。阵营旗号查 `src/war_room.gd` 的 banner_image，保持当前图案。
- 建筑、角色若需要重作，先核对实际环境并确认新资产方向，再完成各变体、分件及原寸验证。

## 展示构图与建筑拼接

按当前比较栏、国策卡内容区或布阵的实际尺寸固定展示槽。三张国策卡中的主展示物对各自内容区中心，护卫分列下方。贴地实体的阴影跟随实际底座或脚点。浮空效果与符号保持自然支撑关系。必要时单独布置卡面构图，持续保持实体比例、朝向与脚线，避免按帧裁切导致动作偏移。

拼接建筑按实际方向看单段、五段、缺口、端部及转接。连续墙道、垛口、墙面和望楼使用同一世界坐标，基底与实际占格对应。少量模块化楼体服务整墙密度，避免每段重复高楼、横图拉伸成纵墙或逐段色缝。额外视觉高度可越过地面占格上方，地面仍需能解释碰撞。

## 验收

先查国策牌、图鉴和场上对象各自的展示入口。按 640×360 和 1280×720 对照单位待机、步行、动作、倒地、镜像队色和脚线。建筑查单段/连续部署、主客场、状态与不同缩放。新增运行资源核对 `tools/web/build.py`。

按任务运行 `tests/unit_book_check.gd`、`tests/unit_frames_check.gd`、`tests/policy_combat_check.gd`、`tests/policy_sync_check.gd`、`tests/policy_touch.gd`。记录展示、实际运行、实体源版本、图集及未覆盖项。仅展示调整时复核原玩法配置与实际规则保持一致。
