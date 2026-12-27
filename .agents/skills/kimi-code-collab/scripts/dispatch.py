"""Preview a request or run a trusted local stdin/stdout adapter once."""
import argparse
import json
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[4]))
from studio import STATE, identifier, read_text


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ticket", type=identifier)
    parser.add_argument("request", type=Path)
    parser.add_argument("--adapter", type=Path, help="trusted standalone Python wrapper")
    parser.add_argument("--run", action="store_true")
    parser.add_argument("--timeout", type=int, default=120)
    args = parser.parse_args()
    request = read_text(args.request).encode("utf-8")
    if len(request) > 24000 or args.timeout < 1:
        parser.error("请求超过 24000 字节或超时值无效")
    if not args.run:
        print(request.decode("utf-8"))
        return
    if not args.adapter or not args.adapter.is_file() or args.adapter.suffix != ".py":
        parser.error("请选择已审核的适配器")
    folder = STATE / "calls" / args.ticket.lower()
    folder.mkdir(parents=True, exist_ok=False)
    (folder / "request.txt").write_bytes(request)
    record = {"ticket": args.ticket, "adapter": args.adapter.name, "state": "started"}
    log = folder / "receipt.json"
    log.write_text(json.dumps(record), encoding="utf-8")
    try:
        with tempfile.TemporaryDirectory() as work:
            run = subprocess.run([sys.executable, "-I", "-B", str(args.adapter.resolve())],
                                 cwd=work, input=request, capture_output=True,
                                 timeout=args.timeout, check=True)
        answer = run.stdout.decode("utf-8").strip()
        if not answer or len(answer) > 24000:
            raise ValueError("回稿为空或过长")
        (folder / "reply.txt").write_text(answer, encoding="utf-8")
        record["state"] = "received"
    except (ValueError, OSError, subprocess.SubprocessError) as exc:
        record["state"] = "unconfirmed"
        record["error"] = type(exc).__name__
        raise SystemExit("调用未确认，请查原任务和回执") from None
    finally:
        temp = log.with_suffix(".tmp")
        temp.write_text(json.dumps(record), encoding="utf-8")
        temp.replace(log)
    print(folder / "reply.txt")


if __name__ == "__main__":
    main()
