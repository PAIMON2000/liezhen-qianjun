"""Read one consistent snapshot. No task mutation or network activity."""
import sys
from html import escape
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[4]))
from studio import SKILLS, connect, snapshot
sys.path.insert(0, str(SKILLS / "studio-organization/scripts"))
from render import hierarchy, page, save

LABELS = {"queued": "待制作", "working": "制作中", "review": "待复核",
          "checking": "复核中", "accepted": "已验收"}


def board(data):
    team = {r["id"]: r for r in data["team"]}
    body = [f'<p>本地快照 · {len(data["task"])} 项任务 · {len(data["event"])} 条记录</p>']
    for row in data["task"]:
        status = row["status"]
        role = row["reviewer"] if status in ("review", "checking") else row["owner"]
        if status == "accepted":
            role = row["lead"]
        events = [e for e in data["event"] if e["task"] == row["id"]]
        body.append(f'<article><b>{escape(row["id"])} · {LABELS[status]}</b> · 修订 {row["rev"]}'
                    f'<p>负责岗位 {escape(team[role]["name"])} · 会话 {escape(row["session"] or "—")}'
                    f' · 范围 {escape(row["scope"])}</p>'
                    f'<details><summary>工单与往来记录 · {len(events)}</summary>')
        for e in events:
            body.append(f'<small>#{e["seq"]} · {escape(e["time"])} · {escape(e["actor"])}'
                        f' → {escape(e["recipient"])} · {escape(e["action"])}</small>'
                        f'<pre>{escape(e["body"])}</pre>')
        body.append("</details></article>")
    return "".join(body) + "<h2>本批组织与隶属</h2>" + hierarchy(team)


if __name__ == "__main__":
    db = connect()
    try:
        db.execute("BEGIN")
        data = snapshot(db)
    finally:
        db.close()
    save("dashboard.html", page("工作室任务簿", board(data)))
