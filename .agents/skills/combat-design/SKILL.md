---
name: combat-design
description: 《列阵千军》虚构策略游戏中编队指令、自动行为、技能结算与数值平衡的设计和回归验证，适用于游戏规则及确定性模拟问题。
---

# 游戏战斗规则与复测

在含 `project.godot` 的工程根目录先核对当前工作树、游戏模式、配置、复现步骤与期望行为。这里讨论游戏内抽象数值、指令和状态机。修改渲染、角色造型及反馈时选择对应美术技能。

## 模块入口

| 任务 | 查找 |
| --- | --- |
| 编队状态、指令和预算 | `src/campaign_model.gd`、`src/campaign_commands.gd` |
| 基础模拟与逐兵状态 | `src/battle.gd`、`src/campaign_combat.gd`、`src/unit_behavior.gd` |
| 会战规则与配置 | `src/campaign_battle_rules.gd`、`data/campaign.json` |
| 游戏内技能与修正 | `src/policy_combat.gd`、`src/policy_state.gd`、`src/rules.gd`、`data/rules.json` |
| 展示与战后统计 | `src/unit_counters.gd`、`src/battle_review.gd` |

核对单位 ID、临时队伍和阵营特殊规则，区分当前实现与拟调整的数值。分别记录指挥状态、编队状态与单兵状态，按实际固定步进追踪第一个分歧与哪一步写入何时生效。预览、渲染、试算不得改变模拟状态及消耗正式随机序列。

## 配对复测

以同种子、同部署、同触发步骤跑旧规则与新规则，一次只改变研究中的规则或输入。比较无令、点选及取消等游戏内状态时记录指令是否接收、结果状态、结算和结束条件。交换游戏阵营及先后顺序复测，按需要加入多编队、边界位置及提前退出的样本。保持原基线，在独立测试状态中实验。

基线和数据表分别对照 `data/campaign.json`、`data/rules.json` 与 `data/results.json`。正式回归基线需要经验证重新生成，避免为让测试通过随意修改期望值。测试既有序列化、重放及同步状态的兼容性。

## 验证

根据变更运行相关 Godot 无头脚本，例如 `tests/check.gd`、`tests/campaign_check.gd`、`tests/campaign_combat_check.gd`、`tests/unit_behavior_cases.gd`、`tests/unit_skill_cases.gd`、`tests/attack_check.gd`、`tests/policy_combat_check.gd`。涉及联机并行状态时复核 `tests/online_integrity_check.gd` 及[联机性能](../online-performance/SKILL.md)。

记录配对数、时间窗、首个状态差异、游戏规则目标、收益与退步，区分单局短窗、统计抽样、完整回归。按影响范围确认既有入口，再记录版本、种子、复现条件、未覆盖场景和待决取舍。
