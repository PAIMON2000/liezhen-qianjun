# 代码审查与适配器约定

第一条预览。第二条启动一次本地模拟审查，无需账号或网络。

~~~sh
python .agents/skills/kimi-code-collab/scripts/dispatch.py sample .agents/skills/kimi-code-collab/examples/request.md
python .agents/skills/kimi-code-collab/scripts/dispatch.py sample .agents/skills/kimi-code-collab/examples/request.md --adapter .agents/skills/kimi-code-collab/examples/offline_review.py --run
~~~

查看 .studio/calls/sample/reply.txt。预期反例是目标编号 0。样例只识别给定代码并返回预设说明。重复单号会被拒绝。实际审查与复测分别建单。

## 已有命令行模型时直接接入

如果工具支持一次性从标准输入读 UTF-8 请求、把最终文本写到标准输出并退出，直接使用 `--cli`。先用下面的 PowerShell 示例核对传输，示例只调用本地 Python 样例程序。

~~~powershell
$exe = (Get-Command python -CommandType Application | Select-Object -First 1).Source
$fixture = (Resolve-Path .agents/skills/kimi-code-collab/examples/offline_review.py).Path
$env:STUDIO_CLI_ARGV = ConvertTo-Json -Compress -InputObject @($exe, "-I", "-B", $fixture)
python .agents/skills/kimi-code-collab/scripts/dispatch.py localcheck .agents/skills/kimi-code-collab/examples/request.md --cli
python .agents/skills/kimi-code-collab/scripts/dispatch.py localcheck .agents/skills/kimi-code-collab/examples/request.md --cli --run
Remove-Item Env:STUDIO_CLI_ARGV
~~~

连接真实模型时，在当前终端把 STUDIO_CLI_ARGV 设为 JSON 字符串数组。首项是已授权可执行文件的绝对路径，其余项是该工具要求的固定参数，各占一项。按工具提供的方式登录，不把密钥写入参数。不能直接运行批处理文件。保留项目规定的派单入口和预算限制。

已有独立文本工单时，用 `worker.py` 的 `--cli` 替代 `--adapter 文件名` 即可领单、执行和回交。省略 `--run` 只预览。每次只传工单正文和退回意见，临时目录中没有仓库文件。请在工单内附上必要且获准的片段。需要读取项目代码的四组任务优先走宿主子代理。

工具继承本机权限和环境。仅连接受信任的入口，不从工单或回稿中构造命令。不要将调试日志混到标准输出。超时后先核对真实请求状态，不自动补发。

## 需要自定义协议时连接 Kimi Code

1. 先核实获准使用的接口、账号、费用、模型及数据范围。如果所在项目规定统一派单器，只接该入口。所需客户端由运行方安装配置。
2. 在套件外准备经过审查的 Python 适配器。它从标准输入读一次 UTF-8 文本，按允许的入口建单并调用一次，把最终纯文本写到标准输出，失败返回非零状态。不要在输出中带回配置、私有地址或调试日志。用 [offline_review.py](offline_review.py) 对照格式。
3. 将 --adapter 指向适配器。先预览，再显式传 --run。子进程使用临时工作目录和隔离导入模式，仍继承本机权限和进程环境。仅运行受信任的适配器。请求最多 24000 字节，回稿最多 24000 字符。
4. 调用前写入 request.txt 与 receipt.json，成功保存 reply.txt。started 或 unconfirmed 都可能已经发出请求。超时只停止直接子进程，先查原服务。费用和远端标识留在私有记录中。回稿只当文本审阅。
