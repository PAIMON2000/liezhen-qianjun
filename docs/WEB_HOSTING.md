# Web 托管与性能基线

`tools/web/build.py` 除游戏包外还生成：

- `build-manifest.json`：提交、工作区状态、源码、引擎、规则集和资产摘要。
- `build-performance.json`：ZIP、原始内容、HTML/WASM/PCK 的 gzip 体积及预算结果。
- `index.html.gz`、`index-<hash>.wasm.gz`、`index-<hash>.pck.gz`：供支持预压缩的托管服务使用。

运行时指标与传输体积分开测量。真实浏览器 E2E 记录首次 Godot 开局所需时间；帧率、内存和触控响应仍需在目标设备上单独测量。

## 缓存与压缩

HTML、WASM 和 PCK 已带内容哈希的资源名，可按以下策略配置生产托管：

- `index.html` 与 `build-manifest.json`：`Cache-Control: no-cache`，每次重新验证。
- `index-<hash>.wasm`、`index-<hash>.pck`：`Cache-Control: public, max-age=31536000, immutable`。
- 对支持 gzip 的客户端，以同名 `.gz` 文件提供预压缩内容，设置 `Content-Encoding: gzip` 和 `Vary: Accept-Encoding`。
- 保持 WASM 的 `Content-Type: application/wasm`，PCK 使用二进制类型；不要对离线单页版本重复解包。

GitHub Pages 不开放完整自定义响应头，Pages 试玩与生产托管分别验收。LAN 服务继续使用 `no-store` 以便测试最新构建。

## 当前基线与预算

按需加载实施后，HTML、WASM、主 PCK 的初始 gzip 合计为 **35,384,078 字节**，主 PCK 原始大小约 26.2 MB。默认阵营动作在主包内，另外 15 个阵营各有独立 `.pck`，选择对应阵营时下载；这些可选包继续随 Release 和 Pages 提供。完整 ZIP 同时包含可选资源，不能以完整 ZIP 大小判断首包成本。

CI 初步预算为 41,000,000 字节，保留小幅正常波动空间；调整预算必须在 PR 中附上优化前后 `build-performance.json`。

```sh
python tools/web/reproduce.py --godot <godot> --max-initial-gzip-bytes 41000000
npm run test:e2e:install
npm run test:e2e
```

预算失败时应先检查新增资源、字体、场景和引擎变化，不以提高平台 300 MB 上限代替首包治理。
