# 新对话如何接班

指向同一台机器、同一工作目录。岗位用 view，会话用 brushA 之类的本地别名。不要把服务商的真实会话地址写进公开工单。任务簿依靠可信协作，有目录写权限的人可以冒用别名。

~~~sh
python studio.py list
python studio.py show route
python studio.py inbox view --after 0
~~~

先看 rev、status、session，再看 history 中的移交、退回和最新消息。每个会话记下自己最后处理的 seq。普通消息不改变修订号，交稿前再读一次。若有人改变验收条件，先向组长确认。

原执行者能操作时，停笔后按[交接模板](../templates/handoff.md)写明稿件位置、检查结果与缺口，执行 handoff。接班人按新修订号延续工作。

原会话丢失时，组长确认旧进程已停、无待回调用且保存原稿，再收回。以下示例假定精简演练组制作中第 2 版。四组模板中 view 的组长是 art，收回命令中的 lead 要换成 show 返回的实际组长代号。

~~~sh
python studio.py requeue route 2 lead "原会话已停，原稿已保留，无待回请求"
python studio.py claim route 3 view brushB
~~~

复核中收回会退回待复核。任务簿无法终止外部进程。旧会话迟到的稿件交组长比对，避免直接覆盖。
