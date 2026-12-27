"""Deterministic transport fixture, no model involved."""
import sys

request = sys.stdin.buffer.read().decode("utf-8")
if "if accepted and target:" not in request:
    sys.exit("仅适用于附带的演练材料")
sys.stdout.buffer.write("离线样例：初始目标 7，接受 0。实际返回 7，预期 0。".encode("utf-8"))
