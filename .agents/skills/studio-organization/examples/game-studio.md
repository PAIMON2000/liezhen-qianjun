# 组长怎样改编组织图

复制[组织模板](../templates/organization.json)为根目录 team.json。键是稳定的岗位代号，name 为显示名，parent 指向上级，job 写负责的结果。只允许一个 parent 为空的最终决策者。跨组供应关系用任务留言表达。

例如给最外层对象加一项，注意字段间的逗号。

~~~json
"fx": {"name":"特效组", "parent":"lead", "job":"验证拒绝反馈与路线的区分度"}
~~~

在未初始化的工作目录执行：

~~~sh
python .agents/skills/studio-organization/scripts/render.py team.json
python studio.py init team.json
python studio.py create flash fx qa rejectflash
~~~

查看 .studio/organization.html。任务由 fx 制作，直接上级 lead 可以收回在途单，qa 复核。初始化时冻结组织，修改模板只影响下批次。工作台显示本批实际组织。换人用会话移交；换层级时新开工作目录，先交代旧单去向。
