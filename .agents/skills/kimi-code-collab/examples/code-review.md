# 代码审查与适配器约定

第一条预览。第二条启动一次本地模拟审查，无需账号或网络。

~~~sh
python .agents/skills/kimi-code-collab/scripts/dispatch.py sample .agents/skills/kimi-code-collab/examples/request.md
python .agents/skills/kimi-code-collab/scripts/dispatch.py sample .agents/skills/kimi-code-collab/examples/request.md --adapter .agents/skills/kimi-code-collab/examples/offline_review.py --run
~~~

查看 .studio/calls/sample/reply.txt。预期反例是目标编号 0。样例只识别给定代码并返回预设说明。重复单号会被拒绝。实际审查与复测分别建单。

## 连接自己的 Kimi Code 入口

1. 先核实获准使用的接口、账号、费用、模型及数据范围。如果所在项目规定统一派单器，只接该入口。所需客户端由运行方安装配置。
2. 在套件外准备经过审查的 Python 适配器。它从标准输入读一次 UTF-8 文本，按允许的入口建单并调用一次，把最终纯文本写到标准输出，失败返回非零状态。不要在输出中带回配置、私有地址或调试日志。用 [offline_review.py](offline_review.py) 对照格式。
3. 将 --adapter 指向适配器。先预览，再显式传 --run。子进程使用临时工作目录和隔离导入模式，仍继承本机权限和进程环境。仅运行受信任的适配器。请求最多 24000 字节，回稿最多 24000 字符。
4. 调用前写入 request.txt 与 receipt.json，成功保存 reply.txt。started 或 unconfirmed 都可能已经发出请求。超时只停止直接子进程，先查原服务。费用和远端标识留在私有记录中。回稿只当文本审阅。
