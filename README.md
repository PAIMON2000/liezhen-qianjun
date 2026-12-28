<h1 align="center">
  <img src="skins/boot_logo.png" alt="列阵千军" width="560">
</h1>

## [🎮 开始在线试玩 ↗](https://paimon2000.github.io/liezhen-qianjun/play/) · [🎨 打开在线素材库 ↗](https://paimon2000.github.io/liezhen-qianjun/)

**84 份图像 · 39 段音效 · 1 份字体**　按阵营搜索，放大查看动作图集、试听音效、输入文字试排。每项都有原文件下载和许可说明，无需下载整个项目。

**完全免费，无需下载的 H5 即时 PVP 策略游戏。** 选一个阵营，招兵布阵，和朋友实时对战。战斗开始后仍能调整队形、绕侧包抄，或调回骑兵守住后排。

这里提供游戏源码和可在线下载的素材。自行运行可选本机试玩或局域网对战，公网匹配需要单独接入宿主服务。

游戏源码基于 **v0.1.1** 的 2026 年 12 月 28 日更新版，包含 16 个阵营、128 个兵种、遭遇战、烬环海战役、地图编辑器与联机对战代码。本次同步了竞技与战役经济、战斗标记、布阵工具、兵种国策、每日残局及缓存升级等改动。

[本次版本更新记录](docs/RELEASE-20261228.md)

[素材清单](docs/assets.csv) · [署名指南](LICENSE-ASSETS.md) · [18 项开发 Skill](.agents/skills/) · [开发时间线](docs/开发时间线.md) · [公开版审查说明](docs/AUDIT.md) · [开源优化计划](docs/OPEN_SOURCE_OPTIMIZATION_PLAN.md)

[English Quick Start](README_EN.md) · [贡献指南](CONTRIBUTING.md) · [变更记录](CHANGELOG.md) · [安全报告](SECURITY.md)

## 把仓库链接交给 AI

可以把下面这段发给能拉取仓库、执行命令的编程助手。

> 克隆 https://github.com/PAIMON2000/liezhen-qianjun 的 main 分支，阅读根目录 AGENTS.md，跑通离线演练，建好四组工作台。告诉我哪些任务可以派给子代理。先不要调用外部模型。

我负责《列阵千军》的游戏方向、资源分配和最终取舍。策划、美术、程序和测试各有组长，能分开验收的任务交给子代理并行完成。可复用的流程与验收经验整理成 Skill。

`main` 有 **18 项 Skill**，包括 14 项专业技能与 4 项协作技能。[实战教程](docs/AI工作室实战.md)和[给 AI 的操作说明](AGENTS.md)配套提供工单、跨会话交接、独立复核、组织图和工作台。公开版用实际游戏源码和脱敏案例演示协作。内部派单记录、个人工作台和服务账号留在私有环境。旧标签 `v0.1.1` 仅含 14 项专业技能。

### 自己运行

需要 Git 和 Python 3.11 或更新版本。工作室工具只用标准库，可以离线运行，无需 Godot。

```sh
git clone https://github.com/PAIMON2000/liezhen-qianjun.git
cd liezhen-qianjun
python -B -X utf8 demo.py
python -B -X utf8 studio.py setup
```

- **检查流程**　`demo.py` 用两个固定的本地程序演练并行交稿、移交、退回和验收。看到 `PASS` 表示离线流程通过。这个过程没有调用 AI。
- **建立工作室**　`setup` 首次创建[四组组织架构](.agents/skills/studio-organization/templates/organization.json)和四张只读工单。用浏览器打开 `.studio/organization.html` 和 `.studio/dashboard.html`。再次运行会保留已有任务并刷新页面。
- **开始派单**　`python studio.py packet order-code coderA` 会生成该版本的领单和交稿指令。由[宿主创建子代理](.agents/skills/multi-ai-collab/references/agent-dispatch.md)，或接入[已授权的命令行工具](.agents/skills/kimi-code-collab/examples/code-review.md)。仅克隆源码不会启动模型。

要验证四组并发建单、派单和本地 CLI 回稿，运行 `python -B -X utf8 tests/studio_test.py`。这些检查只用本地样例。

第一批任务检查同一件事。部队已经在行军，指令点耗尽时玩家再次下令，旧路线还在吗？策划查规则，美术查显示，程序查状态变化，测试找回归用例。每份回稿单独复核。想从自己的需求开始，首次建组时用 `python studio.py init` 代替 `setup`，然后按教程创建工单。

### 组长怎样拆一条需求

以“骑兵绕后，半路改令回援”为例。假设第二次下令时体力不足，骑兵应继续绕后。这时玩家看到的路线应该指向哪里？

| 谁负责 | 可以并行做什么 | 拿什么验收 |
| --- | --- | --- |
| 统筹组长 | 固定阵容和下令时刻，约定谁能修改共用接口 | 同一场景下的操作、判定、画面和回放 |
| 战斗策划与程序 | 判断改令是否生效，记录最后一次有效目标 | 成功回援和拒绝改令两组结果 |
| 界面与表现 | 先用样例事件绘制路线，再接入真实数据 | 改令被拒绝后，路线仍指向侧翼 |
| 独立复核 | 根据原始需求准备反例，检查组合版本 | 可复现的操作步骤、预期和实际结果 |

如果规则日志显示部队仍在绕后，画面却指向回援地点，两组可能都准确描述了自己看到的现象。组长用同一个命令序号对齐证据，就能查出界面读的是点击位置还是实际生效的目标。接班时，把这条复现方法、当前版本和返修负责人一起交给下一位代理。

### 从哪份 Skill 开始

- [组织架构与分工](.agents/skills/studio-organization/SKILL.md) · 从玩家能看到的结果倒推岗位，划清写入范围，安排组长合稿。
- [多 AI 协作](.agents/skills/multi-ai-collab/SKILL.md) · 判断哪些任务适合并行，如何记录调用、控制成本和解决分歧。
- [岗位交接](.agents/skills/office-handoff/SKILL.md) · 让新代理只读工作记录就能找到上次通过的版本、未决事项和下一步。
- [Kimi Code 编程协作](.agents/skills/kimi-code-collab/SKILL.md) · 用一组可离线演练的样例，练习分开制作、独立审查和测试复核。

首次尝试时，可以只设一名组长、一名制作代理和一名复核代理，选一个能复现的小问题跑完一轮。公开稿使用教学样例，调用外部服务时按自己的工具权限和预算配置。

## 运行游戏

进入已克隆的仓库，用 Godot 4.6.2 标准版导入根目录的 `project.godot`，首次导入完成后按 F5。桌面版使用单独的存档目录。

命令行也可以从仓库根目录启动，以下示例假设引擎可执行文件名为 `godot`。

```sh
godot --headless --path . --import
godot --path .
```

## 网页与双人联机

安装与引擎对应的 Web 导出模板、Python 3.11 或更新版本，以及 Node.js 22 或更新版本。推荐 Node.js 24。

```sh
python tools/web/build.py --godot godot
npm ci --ignore-scripts
npm run lan -- 127.0.0.1 8732
```

用两个独立浏览器会话打开终端输出的地址，进入局域网对战，一方建房，另一方加入。两部手机联机时，把上面的回环地址换成房主电脑的局域网 IPv4 地址，两台设备连接同一可信网络。网页包、启动页和局域网二维码会生成在 `exports/project_LZQJ/` 下，关闭服务用 Ctrl+C。

开源版默认不接入生产榜单、云端账号和数据统计。局域网中继默认不接收举报。房主仅在知情自测时添加 `--test-reports`，这会将测试记录写入本机 `.work/reports/lan-test.jsonl`，结束后请删除。另有[可选收件箱示例](tools/web/report_inbox.cjs)，启动游戏不会启动它。

### 存档和可选服务

浏览器存档使用独立的 `lzqj.public.` 前缀。清除本机数据只处理本版本的记录。需要迁移旧浏览器存档时，先关闭游戏，分别将[离线迁移页](tools/web/save_transfer.html)部署在旧版和新版游戏所在站点。确认协议、域名和端口与相应游戏一致，在旧站点手动导出，再在新站点导入到空槽。保留旧档和备份直至核对完成。备份含个人游戏进度，不要公开分享。该工具不迁移宿主、账号、举报和云端数据。

Web 接入层只使用 `window.LzqjHost`。发布者可在网页脚本启动前提供自己的适配对象，按需实现登录和对战、排行榜、存档等接口。缺少适配时可照常本地运行。接口行为和模拟示例见[联机测试](tests/host_transport.test.mjs)。构建时可选 `--report-url` 和 `--analytics`，启用统计的构建仍需用户另行选择。发布者可以通过环境变量 `GAME_WORDLIST` 指定本地 UTF-8 JSON 文件，内容为字符串数组，用于补充文案和房间名称检查。上线前请按自身服务完善[数据说明](docs/privacy.md)。

## 素材与开发

在[在线素材库](https://paimon2000.github.io/liezhen-qianjun/)搜索“橡泉”，可以同时找到主客队动作图集和阵营地表。点击文件路径打开原文件，点击调用入口查看游戏中的使用位置。离线使用时，双击克隆目录中的 `assets.html`。

- [src](src/) 包含战斗模拟、编队、联机同步、战役和界面逻辑。[data](data/) 保存兵种、阵营、战役和地图数据，二次开发见[地图与数据指南](docs/MODDING.md)。
- [skins](skins/) 和 [src/motion](src/motion/) 提供战场、界面与角色动作。[audio/effects](audio/effects/) 收录 39 段合成音效，生成器见 [effects.py](tools/audio/effects.py)，重建音效时需安装 NumPy。
- [.agents/skills](.agents/skills/) 提供美术生产、单位动作、战场布景、战役地图、界面、特效、资产审查、战斗设计和联机性能等流程。每个目录从 `SKILL.md` 开始。
- [tools/web](tools/web/) 包含网页导出、局域网中继和平台适配代码。公开版保留配乐播放接口和[原版曲目署名](audio/music/CREDITS.txt)，不附第三方录音。没有本地配乐时游戏正常运行并保留音效。

## 验证与维护

先运行上面的无头导入命令，再执行以下命令。请使用以下复测入口。每项测试启动前会核验临时用户目录，结束后清理。不要在自己的存档目录直接执行修改存档的测试脚本。

```sh
npm run check
npm test
node tools/retest.mjs godot --headless
python tools/catalog.py --pages
python tools/review_release.py
```

网页构建与体积治理见 [Web 托管说明](docs/WEB_HOSTING.md)。真实浏览器双端复测先运行 `npm run test:e2e:install`，再运行 `npm run test:e2e`。

新增或替换素材前，先复核来源、署名和使用范围，再更新[逐项授权清单](docs/asset-rights.csv)与 [catalog.py](tools/catalog.py) 中的用途。生成器核对文件和摘要后重新生成 HTML、CSV 及 `exports/pages/` 站点。最后一条命令检查纳入版本控制的文件、素材摘要、图片来源标记、公开配置与网站文件。提交前还应检查未跟踪文件，并人工复核文本与图片。GitHub Pages 使用 `gh-pages` 分支的根目录，站点仅包含索引、清单、许可及清单列出的素材。

## 许可

自有代码、文档和开发 Skill 采用 [MIT](LICENSE)。逐项标明的自有美术和合成音效采用 [CC BY 4.0](LICENSE-ASSETS.md)，允许署名后商用与改编。字体、压缩库及引擎的许可见[第三方声明](NOTICE.md)。

原作与美术署名为 **Link-稚子工作室**。衍生作品请清楚标示自己的发布者。
