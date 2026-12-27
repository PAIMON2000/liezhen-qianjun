"""Offline public studio checks, no model, account or network required."""
from concurrent.futures import ThreadPoolExecutor
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SKILLS = ROOT / ".agents/skills"


class StudioTest(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.work = Path(work.name)

    def invoke(self, *args, ok=True, env=None):
        result = subprocess.run([sys.executable, "-B", "-X", "utf8", *args], cwd=self.work,
                                capture_output=True, encoding="utf-8", timeout=30, env=env)
        self.assertEqual(result.returncode == 0, ok, result.stderr)
        return result.stdout

    def cli(self, *args, ok=True):
        out = self.invoke(ROOT / "studio.py", *args, ok=ok)
        return json.loads(out) if ok else None

    def follow(self, command, ok=True):
        prefix, script, *args = shlex.split(command)
        self.assertEqual((prefix, script), ("python", "studio.py"))
        return self.cli(*args, ok=ok)

    def test_setup(self):
        with ThreadPoolExecutor(2) as pool:
            batches = list(pool.map(lambda _: self.cli("setup"), range(2)))
        self.assertEqual(sum(b["new"] for b in batches), 1)
        self.assertEqual(len(batches[0]["tasks"]), 4)
        for path in batches[0]["pages"]:
            page = (self.work / path).read_text(encoding="utf-8")
            for label in ["策划组长", "美术组长", "程序组长", "测试组长"]:
                self.assertIn(label, page)
        for key, lead in [("rule", "planning"), ("view", "art"), ("code", "engineering"), ("test", "testing")]:
            task = "order-" + key
            maker = self.cli("packet", task, "makerA")
            self.assertEqual(maker["lead"], lead)
            for cmd in maker["start"]:
                self.follow(cmd)
            self.cli("packet", task, "other", ok=False)
            self.follow(maker["start"][-1], ok=False)
            (self.work / maker["output"]).write_text("离线测试回稿", encoding="utf-8")
            self.assertEqual(self.follow(maker["submit_one"][0])["status"], "review")
            self.cli("packet", task, "makerA", ok=False)
            reviewer = self.cli("packet", task, "reviewB")
            for cmd in reviewer["start"]:
                self.follow(cmd)
            (self.work / reviewer["output"]).write_text("模拟复核", encoding="utf-8")
            self.assertEqual(self.follow(reviewer["submit_one"][0])["status"], "accepted")
        self.assertTrue(all(t["status"] == "accepted" for t in self.cli("setup")["tasks"]))

    def test_keep_existing(self):
        self.cli("init", "--demo")
        batch = self.cli("setup")
        self.assertFalse(batch["new"])
        self.assertEqual(len(batch["roles"]), 5)
        self.assertEqual(batch["tasks"], [])

    def test_cli(self):
        self.cli("init")
        examples = SKILLS / "kimi-code-collab/examples"
        request = examples / "request.md"
        self.cli("create", "reviewone", "logic", "qa", "source", request)
        args = [SKILLS / "multi-ai-collab/scripts/worker.py", "reviewone", "1", "logic", "reader", "--cli"]
        self.invoke(*args, "--run", ok=False, env=dict(os.environ, STUDIO_CLI_ARGV="[]"))
        argv = [sys.executable, "-I", "-B", str(examples / "offline_review.py")]
        env = dict(os.environ, STUDIO_CLI_ARGV=json.dumps(argv))
        self.invoke(*args, env=env)
        self.assertEqual(self.cli("list")[0]["status"], "queued")
        self.assertFalse((self.work / ".studio/calls").exists())
        self.invoke(*args, "--run", env=env)
        row = self.cli("show", "reviewone")["task"]
        self.assertEqual(row["status"], "review")
        self.assertIn("离线样例", row["result"])
        receipt = self.work / ".studio/calls/job-reviewone-2/receipt.json"
        self.assertEqual(json.loads(receipt.read_text(encoding="utf-8"))["state"], "received")


if __name__ == "__main__":
    unittest.main()
