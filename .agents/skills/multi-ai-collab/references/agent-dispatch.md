# 三种调度方式

## 宿主支持子代理

四组工作台建好后，运行 `python studio.py packet order-code coderA`，把返回值和同一工作目录交给宿主创建的程序会话。完成后核对 show，再用 `python studio.py packet order-code auditA` 给独立会话发复核单。packet 按角色、版本、会话别名生成不同的指令。交接后先执行 show 和 inbox，已在途的工单不能重复派发。

获得本轮授权后，组长通过宿主提供的子代理工具创建独立会话。选择共享本地任务簿的运行环境。核对任务状态，给子代理发送如下任务，代号按实际工单替换。

> 你负责 view 岗，别名 brushA。进入约定工作目录，执行 python studio.py show route 和 python studio.py inbox view。任务处于 queued、修订 1、owner 是 view 时，执行 python studio.py claim route 1 view brushA。领单成功后按 brief 写自己的回稿到 brushA.md。交稿前复查消息和版本。用 python studio.py deliver route 2 brushA brushA.md 回交。返回任务号、修订号和实际验证情况。只写自己的稿件，不自行验收或转派。

组长私下保留宿主实际执行标识与本地别名的映射。工具返回执行标识后才登记派发。收到完成消息后查 show。活跃代理可通过宿主消息提醒读 inbox。已结束的会话要由宿主恢复或新开上下文。任务簿本身不会唤醒聊天窗口。

## 多个已有会话

每个会话指向同一个本地目录。独立工作树、跨机器或远程容器各有自己的文件系统时，让统筹独占任务簿，按实际回稿代录并注明来源。详见[实战教程](../../../../docs/AI工作室实战.md)。

## 自动运行一个工作进程

可以用受信任的命令行程序直接读写标准输入输出，详见[CLI 设置与离线验证](../../kimi-code-collab/examples/code-review.md)。下面演示独立 Python 适配器。

从已初始化的空任务簿开始。第二条只打印发送内容，第三条显式执行离线样例。

~~~sh
python studio.py create ruleone rules qa command .agents/skills/multi-ai-collab/examples/rules.md
python .agents/skills/multi-ai-collab/scripts/worker.py ruleone 1 rules solver --adapter .agents/skills/multi-ai-collab/examples/local_agent.py
python .agents/skills/multi-ai-collab/scripts/worker.py ruleone 1 rules solver --adapter .agents/skills/multi-ai-collab/examples/local_agent.py --run
python studio.py show ruleone
~~~

预期为 review 第 3 版。worker 先领取，经派单脚本调用一个适配器，把纯文本回稿送入待复核状态。仅发送 brief 和退回意见。若返修依赖旧稿，把必要片段放进已脱敏的退回意见。失败时保留 working，查 .studio/calls 和服务端记录再决定交稿或收回。实际外接方式见[适配器约定](../../kimi-code-collab/examples/code-review.md)。
