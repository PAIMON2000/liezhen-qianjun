"""Offline integration exercise. Every run uses a new workspace."""
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent
SKILLS = ROOT / ".agents/skills"
MULTI = SKILLS / "multi-ai-collab"
TEMPLATES = MULTI / "templates"
OFFICE = SKILLS / "office-handoff"
CODE = SKILLS / "kimi-code-collab"


def demo(folder):
    def invoke(script, *args, success=True):
        proc = subprocess.run([sys.executable, "-B", "-X", "utf8", str(script), *map(str, args)],
                              capture_output=True, cwd=folder, encoding="utf-8", timeout=30)
        if (proc.returncode == 0) != success:
            raise RuntimeError((args, proc.stderr))
        return proc.stdout

    def cli(*args, success=True):
        text = invoke(ROOT / "studio.py", *args, success=success)
        return json.loads(text) if success else None

    cli("init", "--demo")
    invoke(SKILLS / "studio-organization/scripts/render.py")

    def worker(role):
        cli("create", role, role, "qa", role, MULTI / "examples" / (role + ".md"))
        invoke(MULTI / "scripts/worker.py", role, 1, role, role + "One",
               "--adapter", MULTI / "examples/local_agent.py", "--run")
        return cli("show", role)["task"]["result"]

    with ThreadPoolExecutor(2) as pool:
        results = list(pool.map(worker, ["rules", "view"]))
    if results != ["生效目标=0", "路线终点=0"]:
        raise RuntimeError(results)
    for role in ("rules", "view"):
        cli("claim", role, 3, "qa", "audit")
        proof = folder / (role + ".md")
        proof.write_text("脚本按给定预期比对，目标为 0。仅演练验收流程。", encoding="utf-8")
        cli("accept", role, 4, "audit", proof)

    cli("create", "route", "view", "qa", "layer")
    cli("create", "collision", "rules", "qa", "layer", success=False)
    cli("send", "route", "lead", "view", "按第二版事件检查拒绝分支")
    if cli("inbox", "view")[-1]["action"] != "message":
        raise RuntimeError("收件箱缺少补充消息")
    cli("claim", "route", 1, "view", "first")
    cli("handoff", "route", 2, "first", "second", OFFICE / "templates/handoff.md")
    wrong = folder / "wrong.md"
    wrong.write_text("拒绝时也显示回援目标。", encoding="utf-8")
    cli("deliver", "route", 2, "first", wrong, success=False)
    cli("deliver", "route", 3, "second", wrong)
    cli("claim", "route", 4, "qa", "first", success=False)
    cli("claim", "route", 4, "qa", "audit")
    cli("reject", "route", 5, "audit", TEMPLATES / "rework.md")
    cli("claim", "route", 6, "view", "second")
    cli("deliver", "route", 7, "second", TEMPLATES / "delivery.md")
    cli("claim", "route", 8, "qa", "audit")
    cli("accept", "route", 9, "audit", TEMPLATES / "review.md")
    if not all(t["status"] == "accepted" for t in cli("list")):
        raise RuntimeError("任务未闭环")
    call = [CODE / "scripts/dispatch.py", "sample", CODE / "examples/request.md",
            "--adapter", CODE / "examples/offline_review.py"]
    invoke(*call)
    invoke(*call, "--run")
    invoke(*call, "--run", success=False)
    invoke(OFFICE / "scripts/dashboard.py")
    print("PASS · 2 个并行进程、3 项演练任务、1 次移交、1 次退回及重复派单拦截")
    print(folder / ".studio/dashboard.html")


if __name__ == "__main__":
    target = ROOT / ".studio"
    target.mkdir(exist_ok=True)
    demo(Path(tempfile.mkdtemp(prefix="exercise-", dir=target)))
