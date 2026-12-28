# 参与《列阵千军》开发

欢迎修正规则、Web 与联机、地图编辑器、素材和文档。请先阅读 [README](README.md)、[开源优化计划](docs/OPEN_SOURCE_OPTIMIZATION_PLAN.md)及对应模块的测试。

## 环境与首次运行

- Godot `4.6.2.stable.official.71f334935` 标准版及对应 Web 导出模板。
- Node.js 22 或更新版本，推荐 24。
- Python 3.11 或更新版本。
- Windows、macOS 或 Linux；涉及浏览器和触控的改动还需注明实际验证平台。

```sh
git clone https://github.com/PAIMON2000/liezhen-qianjun.git
cd liezhen-qianjun
godot --headless --path . --import
npm ci --ignore-scripts
godot --path .
```

命令示例假设 Godot 可执行文件名为 `godot`。也可在支持的脚本中传入完整路径。

## 模块地图

| 范围 | 主要入口 | 常用测试 |
| --- | --- | --- |
| 战斗模拟、阵营与兵种 | `src/battle.gd`、`src/campaign_combat.gd`、`src/unit_behavior.gd`、`data/campaign.json` | `attack_check`、`campaign_combat_check`、`check` |
| 布阵、输入与界面 | `src/campaign.gd`、`src/campaign_input.gd`、`src/campaign_renderer.gd`、`src/ui_a_theme.gd` | `campaign_touch`、`mobile_layout`、`interface_skin_check` |
| 烬环海战役与存档 | `src/realm.gd`、`src/realm_view.gd`、`src/realm_store.gd` | `realm_check`、`realm_store_check` |
| 联机与帧同步 | `src/versus.gd`、`src/lockstep.gd`、`tools/web/host_transport.js`、`tools/web/lan_relay.cjs` | `online_integrity_check`、`versus_check`、`host_transport.test.mjs` |
| 地图与地图编辑器 | `src/field_features.gd`、`src/custom_maps.gd`、`map_editor/` | `custom_maps_check`、`map_editor_check`、`new_maps`、`tools/validate_data.py` |
| Web 构建与宿主适配 | `tools/web/build.py`、`tools/web/shell.html`、`tools/web/versus.js` | `build_ruleset.test.mjs`、`webgl_patch.test.mjs`、`sound_web.test.mjs` |
| 素材、许可与素材库 | `skins/`、`src/motion/`、`audio/`、`tools/catalog.py` | `tools/review_release.py`、`unit_frames_check` |

各开发流程另见 `.agents/skills/`。美术改动先阅读对应生产 Skill，不把离线样稿当作实机验收。

## 修改流程

1. 从最新 `main` 建立主题分支，一个分支只处理一个可独立验收的主题。
2. 修改前确认工作区中的已有改动，不覆盖他人内容。
3. 先运行相关测试，再按范围运行完整检查。
4. 更新受影响的文档、测试、数据 Schema、构建清单和许可记录。
5. 提交前检查 diff、未跟踪文件和本机构建产物，不提交存档、日志、凭据、报告记录或临时服务文件。
6. PR 中说明行为变化、验证环境、实际命令、结果和未覆盖平台。

## 代码与数据约定

- GDScript 使用 Tab 和 `snake_case`；JavaScript、Python 使用四空格。遵循 `.editorconfig`、UTF-8 与 LF。
- 保持模拟确定性：相同开局、种子和已确认输入必须产生相同结果。渲染、预览和 AI 试算不得写正式状态或消耗正式随机序列。
- 修改兵种时同步核对配置 ID、招募表、初始阵容、图集、图鉴、测试与文档。
- `src/motion/` 是生成物，应从对应源稿和生成器重建。
- `data/results.json` 由复测工具生成，不手工修改校验值。
- 新增或移动资源时检查代码、场景、构建清单、素材目录和许可引用。

## 测试

将 `<godot>` 替换为 Godot 4.6.2 可执行文件路径：

```sh
npm run check
npm test
node tools/retest.mjs <godot> --headless
python tools/catalog.py --pages
python tools/review_release.py
python tools/web/build.py --godot <godot>
```

开发中可选择关联测试：

```sh
node tools/retest.mjs <godot> --changed
node tools/retest.mjs <godot> --changed --ui
node tools/retest.mjs <godot> --only online_integrity_check versus_check check
```

`tools/review_release.py` 会拒绝有未提交修改的 Git 工作树，应在提交前按项目流程审查并暂存交付内容后运行，或对干净源码归档运行。不要为了让检查通过而提交本机输出。

真实浏览器双端测试先安装浏览器，再运行 E2E；需要先有当前 Web 构建：

```sh
python tools/web/build.py --godot <godot>
npm run test:e2e:install
npm run test:e2e
```

每个 Godot 用例必须使用 `tools/retest.mjs` 或 `tools/run_test.mjs` 的存档与日志隔离。不要直接对玩家存档目录运行修改数据的测试。

## 素材与许可

- 新素材先确认来源、署名、商用和改编权限，再更新 `docs/asset-rights.csv` 与 `tools/catalog.py`。
- 自有代码和文档使用 MIT，自有美术与合成音效使用 CC BY 4.0，第三方组件保留原许可。
- 不接受来源不明、含个人信息或无权再分发的素材。
- 公开版不包含生产凭据、用户存档、真实举报记录和内部协作资料。

## 安全与发布

安全问题请按 [SECURITY](SECURITY.md) 私下报告，不在公开 Issue 中附可利用细节或个人数据。发布、Pages、分支保护和仓库设置见[维护者手册](docs/MAINTAINING.md)。
