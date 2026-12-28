# 地图与数据二次开发

## 数据契约

- `data/campaign.json` 的结构见 [campaign.schema.json](schema/campaign.schema.json)。阵营的 `id` 是字符串标识；`recruits` 和开局 `units` 使用从 0 开始的兵种数组下标，不要把字符串兵种 `id` 填入这些位置。
- 自定义地图结构见 [custom-map.schema.json](schema/custom-map.schema.json)。地图槽位为 1000～9999；墙体与林地矩形为 `[x, y, width, height]`，宽高均为 16～500。
- `houses` 和 `lots` 的数量必须与 `walls` 一致，索引一一对应。自定义地图名称最多 14 个字符，不能包含控制字符或方向覆盖字符。
- 示例：[examples/custom_map.json](../examples/custom_map.json)。示例用于说明格式，推荐通过游戏内地图编辑器保存实际地图，不要直接覆盖玩家存档。

## 校验

从仓库根目录运行：

```sh
python tools/validate_data.py
python tools/validate_data.py --custom-map examples/custom_map.json
```

`npm run check` 会同时校验全部阵营、兵种和内置地图。无效数据会输出具体 JSON 路径并返回非零退出码。校验器只使用 Python 标准库；Schema 文件供编辑器和其他校验工具复用。

## 新增或修改兵种

1. 在 `units` 中添加唯一字符串 `id`，并用 `type` 指定 `behavior_profiles` 中已有的行为；省略 `type` 时以 `id` 作为行为名。
2. 核对数值、技能引用、阵营 `recruits`、初始阵容、图集、图鉴、测试和文档。
3. 技能名必须存在于 `skill_profiles`，行为名必须存在于 `behavior_profiles`。
4. 运行相关 Godot 回归及完整数据检查。不要用通过改变已有兵种下标的方式插入新兵，避免破坏存档和回放引用。

## 联机与兼容

- `data/campaign.json`、`data/comp_maps.json` 和模拟代码参与规则集摘要。修改后双方应使用同一规则集。
- 自定义地图由房主提供几何快照，加入者不能依赖自己同槽位的地图内容。
- 数据版本升级需要同时检查旧存档、回放和帧同步，不能让旧数据静默产生不同结果。
- 不提交真实玩家存档、房间凭证、举报记录、个人信息或生产配置。

详细验证命令见 [CONTRIBUTING](../CONTRIBUTING.md)，当前实施顺序见[开源优化计划](OPEN_SOURCE_OPTIMIZATION_PLAN.md)。
