"""Run one assigned task through a reviewed adapter. Never auto-approve."""
import argparse
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[4]))
from studio import SKILLS, STATE, identifier, parse, run
sys.path.insert(0, str(SKILLS / "kimi-code-collab/scripts"))
from dispatch import cli_command


def execute(*argv):
    return run(parse(argv))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("task", type=identifier)
    p.add_argument("rev", type=int)
    p.add_argument("role", type=identifier)
    p.add_argument("session", type=identifier)
    target = p.add_mutually_exclusive_group(required=True)
    target.add_argument("--adapter", type=Path)
    target.add_argument("--cli", action="store_true")
    p.add_argument("--run", action="store_true")
    a = p.parse_args()
    row = execute("show", a.task)["task"]
    if row["status"] != "queued" or row["owner"] != a.role or row["rev"] != a.rev:
        p.error("任务版本或岗位不可领")
    if a.cli:
        try:
            cli_command()
        except ValueError as exc:
            p.error(str(exc))
    elif not a.adapter.is_file() or a.adapter.suffix != ".py":
        p.error("需要独立 Python 适配器")
    prompt = row["brief"]
    if row["feedback"]:
        prompt += "\n退回意见：\n" + row["feedback"]
    if len(prompt.encode("utf-8")) > 24000:
        p.error("请缩短工单")
    if not a.run:
        print(prompt)
        return
    claimed = execute("claim", a.task, str(a.rev), a.role, a.session)
    ticket = f"job-{a.task.lower()}-{claimed['rev']}"
    folder = STATE / "requests"
    folder.mkdir(exist_ok=True)
    request = folder / (ticket + ".txt")
    with request.open("x", encoding="utf-8", newline="\n") as out:
        out.write(prompt)
    dispatch = SKILLS / "kimi-code-collab/scripts/dispatch.py"
    target_args = ["--cli"] if a.cli else ["--adapter", str(a.adapter)]
    subprocess.run([sys.executable, "-B", str(dispatch), ticket, str(request),
                    *target_args, "--run"], check=True)
    reply = STATE / "calls" / ticket / "reply.txt"
    finished = execute("deliver", a.task, str(claimed["rev"]), a.session, str(reply))
    print(f"{finished['id']} r{finished['rev']} {finished['status']}")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    main()
