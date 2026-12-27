<h1 align="center">
  <img src="skins/boot_logo.png" alt="列阵千军" width="560">
</h1>

## [🎨 打开在线素材库 · 预览与单独下载 ↗](https://paimon2000.github.io/liezhen-qianjun/)

**83 份图像 · 39 段音效 · 1 份字体**　按阵营搜索，放大查看动作图集、试听音效、输入文字试排。每项都有原文件下载和许可说明，无需下载整个项目。

**完全免费，无需下载的 H5 即时 PVP 策略游戏。** 选一个阵营，招兵布阵，和朋友实时对战。战斗开始后仍能调整队形、绕侧包抄，或调回骑兵守住后排。

这里提供游戏源码和可在线下载的素材。自行运行可选本机试玩或局域网对战，公网匹配需要单独接入宿主服务。

本仓库对应 **v0.1.1**，包含 16 个阵营、128 个兵种、遭遇战、烬环海战役、地图编辑器与联机对战代码。

[素材清单](docs/assets.csv) · [署名指南](LICENSE-ASSETS.md) · [14 项开发 Skill](.agents/skills/) · [公开版审查说明](docs/AUDIT.md)

## 运行游戏

下载并解压 [v0.1.1 源码](https://github.com/PAIMON2000/liezhen-qianjun/archive/refs/tags/v0.1.1.zip)。用 Godot 4.6.2 标准版导入根目录的 `project.godot`，首次导入完成后按 F5。桌面版使用单独的存档目录。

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

在[在线素材库](https://paimon2000.github.io/liezhen-qianjun/)搜索“橡泉”，可以同时找到主客队动作图集和阵营地表。点击文件路径打开原文件，点击调用入口查看游戏中的使用位置。离线使用时，解压源码后双击根目录的 `assets.html`。

- [src](src/) 包含战斗模拟、编队、联机同步、战役和界面逻辑。[data](data/) 保存兵种、阵营、战役和地图数据。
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

新增或替换素材前，先复核来源、署名和使用范围，再更新[逐项授权清单](docs/asset-rights.csv)与 [catalog.py](tools/catalog.py) 中的用途。生成器核对文件和摘要后重新生成 HTML、CSV 及 `exports/pages/` 站点。最后一条命令检查纳入版本控制的文件、素材摘要、图片来源标记、公开配置与网站文件。提交前还应检查未跟踪文件，并人工复核文本与图片。GitHub Pages 使用 `gh-pages` 分支的根目录，站点仅包含索引、清单、许可及清单列出的素材。

## 许可

自有代码、文档和开发 Skill 采用 [MIT](LICENSE)。逐项标明的自有美术和合成音效采用 [CC BY 4.0](LICENSE-ASSETS.md)，允许署名后商用与改编。字体、压缩库及引擎的许可见[第三方声明](NOTICE.md)。

原作与美术署名为 **Link-稚子工作室**。衍生作品请清楚标示自己的发布者。
