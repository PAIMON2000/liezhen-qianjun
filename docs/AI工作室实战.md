# 从一个 AI 对话开始，搭建游戏工作室

## 从 main 建立四个组

把[仓库链接](https://github.com/PAIMON2000/liezhen-qianjun)交给能执行命令的 AI，让它按 [AGENTS.md](../AGENTS.md) 搭建。也可以自己在克隆的根目录运行 `python studio.py setup`。你会得到一份 SQLite 任务簿和两张本地网页。脚本会保留已有批次。以下四张单使用本仓库里的游戏代码，首轮只读，回答指令点用尽后改令会怎样。

| 组长 | 岗位 | 查什么 | 生成派单词 |
| --- | --- | --- | --- |
| planning 策划 | rules | 下令的前提和预期 | `python studio.py packet order-rule planA` |
| art 美术 | view | 拖动预览和生效路线 | `python studio.py packet order-view artA` |
| engineering 程序 | logic | 拒绝分支和状态写入点 | `python studio.py packet order-code coderA` |
| testing 测试 | tester | 现有覆盖和缺失用例 | `python studio.py packet order-test testA` |

统筹给每个会话分配不同别名。将 packet 返回的指令和本地工作目录交给对应的子代理。它在 start 中查单、查消息、领单，将回稿写到 output，再执行 submit_one 中的一条命令。不共享目录时由统筹代录。命令失败先核对状态，不猜测新版本。分工和实发的区别见[调度方法](../.agents/skills/multi-ai-collab/references/agent-dispatch.md)。

一份稿件进入 review 后，例如执行 `python studio.py packet order-code auditA`，再由宿主把指令交给另一位独立复核者。退回后重新生成制作指令。用 `python studio.py setup` 查看当前状态、刷新页面。将策划预期、显示来源、程序分支和用例逐项对照，再决定是否修改。这四张单没有预设答案。

如果准备接入自己的项目，首次运行 `python studio.py init` 创建空的四组任务簿。用 `python studio.py create feature logic qa moduleA brief.md` 从自己的需求新建工单。用 `python studio.py show feature` 核对任务的 lead 为 engineering。之后可以运行 setup 生成页面，它不会补入样例任务。

## 单独练习一次交接

下面从一个新的工作目录开始，使用[精简演练组](../.agents/skills/studio-organization/templates/demo.json)。假设一条命令被拒绝后，骑兵继续绕后，画面上的路线却指向回援地点。组长怎样让规则、表现和测试三个岗位一起找出问题？

## 先看一次完整交付

进入含 studio.py 的目录，使用 Python 3.11 或更新版本。只用标准库。命令中的 python 也可以换成系统对应的 Python 3 启动器。

~~~sh
python -B -X utf8 demo.py
~~~

打开终端最后打印的 dashboard.html，展开 route。你会看到旧稿、交接、退回原因和新稿。两个并行进程分别算出生效目标和路线终点，第三项任务演练返修。每次运行使用独立的本地目录。演练使用确定性程序和样例回稿，不调用模型。任务簿、回执和网页都在 .studio 目录内，不能作为公开示例直接上传。

## 1. 给统筹一个能验证的目标

以下文字可以交给支持工具调用的 AI。按实际权限选择是否允许启动子代理。

> 你是本批统筹。只处理演练目录。玩家先派骑兵绕后，再改令回援。若第二条命令被拒绝，画面应保留侧翼路线。先读组织配置，指派规则、表现和独立复核。你保管共用接口，制作代理只交自己的结果。每轮按任务簿中的版本和证据报告。只允许本地演练，无外部模型调用、提交或发布权限。

先确定可用执行位。两个并发位可以先跑规则和表现，等结果都回来再创建复核上下文。嵌套代理不可用时，组长交回拆分计划，由顶层会话负责真正创建子代理。

## 2. 建立组织

以下手动演练从尚未初始化的仓库根目录开始，和 demo.py 的独立批次互不影响。已有任务簿时可将仓库克隆到另一个目录练习。

~~~sh
python studio.py init --demo
python .agents/skills/studio-organization/scripts/render.py
~~~

打开 .studio/organization.html。制作人决定取舍；lead 负责共同基准；rules 和 view 交付；qa 独立向制作人汇报。组长可以增设下级岗位，步骤见[组织配置示例](../.agents/skills/studio-organization/examples/game-studio.md)。同一任务只让一个人写入同一范围。

## 3. 组长派单

~~~sh
python studio.py create route view qa routeview
python studio.py send route lead view "重点验证目标编号为零时的表现"
python studio.py list
~~~

create 后依次是任务编号、制作岗位、复核岗位、写入范围代号，可再传一个 UTF-8 工单文件。任务编号用小写字母开头，代号允许字母、数字、短横线和下划线。省略文件会用[示例工单](../.agents/skills/multi-ai-collab/templates/task.md)。本例初始 rev 为 1。

**派单与启动是两步。** create 把工单写进岗位收件箱。实际启动可选下面任意一种方式。一次任务只让一个入口领单。

## 4. 实际调度子代理

- 已有多个会话时，将下面第 5、6 步交给两个会话，第 7 步交给独立复核者。也可用三个终端练习。
- 宿主支持创建子代理时，让统筹使用其原生创建工具，传入工作目录、岗位、工单号、修订号、允许的操作和回交方式。可直接使用[派单提示词](../.agents/skills/multi-ai-collab/references/agent-dispatch.md)。如果使用该提示词直接交稿，跳过手动移交示例，以 show 的实际版本继续。
- 要通过程序自动领单、执行、回交，运行同页的 worker.py 示例。它使用另一个编号 ruleone。接入真实模型前先验证[适配器](../.agents/skills/kimi-code-collab/examples/code-review.md)。套件不包含任何账号或付费配置。

## 5. 会话 A 领单并通知组长

~~~sh
python studio.py inbox view
python studio.py claim route 1 view brushA
python studio.py send route view lead "已复现问题，准备移交"
python studio.py inbox lead --after 0
~~~

brushA 是本地会话别名。领单后修订号变为 2。消息带全局序号 seq，记住最后处理过的序号，下次传给 --after。收件箱是持久记录，需要主动读取。通知和留言不会更改工单修订号。

## 6. 换会话接班

A 停止写入后执行：

~~~sh
python studio.py handoff route 2 brushA brushB .agents/skills/office-handoff/templates/handoff.md
~~~

B 在同一目录打开新对话，执行：

~~~sh
python studio.py show route
python studio.py inbox view
~~~

检查当前会话为 brushB，状态 working，修订号 3。读完最近移交记录再接手。原会话丢失时，按[收回流程](../.agents/skills/office-handoff/references/session-recovery.md)处理。

为了演示退回，下面用错误稿走一轮。把“即使拒绝也将路线改为回援”写入根目录 wrong.md，或直接使用随附的[错误稿](../.agents/skills/multi-ai-collab/examples/wrong.md)。

~~~sh
python studio.py deliver route 3 brushB .agents/skills/multi-ai-collab/examples/wrong.md
~~~

## 7. 独立复核、退回与返修

让独立会话先根据原始目标写预期，再读稿。确认错误后执行：

~~~sh
python studio.py inbox qa
python studio.py claim route 4 qa audit
python studio.py reject route 5 audit .agents/skills/multi-ai-collab/templates/rework.md
~~~

B 阅读退回原因，领取第 6 版并交付修正稿。

~~~sh
python studio.py show route
python studio.py claim route 6 view brushB
python studio.py deliver route 7 brushB .agents/skills/multi-ai-collab/templates/delivery.md
~~~

复核者重跑输入，包括接受目标 0 后又拒绝回援。符合才验收。

~~~sh
python studio.py claim route 8 qa audit
python studio.py accept route 9 audit .agents/skills/multi-ai-collab/templates/review.md
python studio.py show route
~~~

最终是 accepted 第 10 版。实际开发请用自己的证据替换样例。验收只覆盖工单约定的结果，接入、送审、公开发布各自核对授权。

## 8. 生成工作台

~~~sh
python .agents/skills/office-handoff/scripts/dashboard.py
~~~

打开 .studio/dashboard.html，查看组织、每项任务当前责任人和完整历史。页面是快照，更新后重新生成。输入会原样作为转义后的文本展示，勿放入私人资料。工作台不执行回稿。

## 9. 复盘并更新技能

这次返修暴露出一条通用经验：用命令接受结果驱动路线显示，验证拒绝和目标编号 0。将这类可复现的判断写入原专业 Skill。把一次性的姓名、任务编号、内部链接、费用和执行记录留在本地。

## 10. 下一批复用什么

复制四个技能目录和根目录的 studio.py、demo.py、docs，重新填写岗位和工单。新目录从 init 开始。保留原批次的证据，不复制运行数据库。遇到同范围冲突或版本过期，查[并发边界](../.agents/skills/multi-ai-collab/references/parallel-work.md)与[返修办法](../.agents/skills/multi-ai-collab/references/conflict-resolution.md)。

任务簿为同一台机器上的可信协作设计。会话别名不是身份认证。它记录消息和证据，不代管系统文件权限，也不跨设备同步。
