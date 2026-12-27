"""Offline deterministic worker. Replace only with an authorized adapter."""
import sys

lines = sys.stdin.buffer.read().decode("utf-8").splitlines()
role = lines[0].split()[-1]
if role not in ("rules", "view"):
    sys.exit("未知演练岗位")
target = 7
for line in lines[2:]:
    valid, value = map(int, line.split())
    if valid:
        target = value
label = "生效目标" if role == "rules" else "路线终点"
sys.stdout.buffer.write(f"{label}={target}".encode("utf-8"))
