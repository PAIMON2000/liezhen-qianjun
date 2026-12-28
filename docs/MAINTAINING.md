# 维护者手册

本文记录需要仓库管理员或发布者执行的操作。凭据只放在受控的仓库或托管服务密钥配置中，不写入源码。

## 仓库设置

- [ ] 在 About 中设置主题：`godot`、`gdscript`、`rts`、`pixel-art`、`multiplayer`、`h5-game`。
- [ ] 启用私密漏洞报告，并核对 [SECURITY](../SECURITY.md) 的入口。
- [ ] 按协作需要启用 Discussions；未启用时以 Issue 作为公开讨论入口。
- [ ] 为 Issue 模板使用到的标签建立对应标签。
- [ ] 保护 `main`：要求 PR、必需的 `verify` 检查和线性历史；限制管理员绕过检查。
- [ ] 保护 Release 标签，避免已发布版本被悄悄改写。

## 必需检查与 Pages

快速 CI 就绪后，先把 `verify` 的静态检查、Node 测试和 Web 构建加入状态检查。完整 Godot 回归稳定后，再增加对应分片与浏览器 E2E。

Pages 可由 `publish-play` 工作流发布，也可由管理员使用 `gh-pages` 分支根目录：

- 根目录继续提供素材库。
- `play/` 只放开源公开配置的 Web 试玩。
- 发布前确认不包含生产账号、榜单、举报、统计配置和用户数据。
- 部署后验证素材库、`play/`、许可链接和浏览器控制台。

## 发布顺序

1. 对齐 `project.godot`、`package.json`、README 和 `CHANGELOG.md` 的版本。
2. 从干净、已审查的目标提交运行完整检查和 Web 构建。
3. 核对构建 manifest、规则集 ID、素材摘要、ZIP 和 SHA-256。
4. 在候选环境完成真实浏览器双端验收；涉及触控时补真实设备检查。
5. 创建带说明的 Release。运行 `release-web` 并输入与 `project.godot` 一致的现有标签，上传 Web ZIP、HTML、manifest 和 SHA-256；重复资产名会使命令失败，避免覆盖旧产物。
6. 运行 `publish-play` 部署 Pages，核对线上版本与 Release 的构建 ID。
7. 记录已知限制和回滚版本。需要回滚时保留源码标签和素材库，撤下受影响构建。

## 公网服务

公网账号、榜单、云存档、举报、统计和中继需要单独评审。发布者必须补充实际接收者、用途、保存期限、联系与删除途径，并配置 TLS/WSS、限流、监控和密钥轮换。具体检查见[公网部署安全边界](PUBLIC_DEPLOYMENT.md)。默认开源版不要求这些服务。
