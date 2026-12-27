"""Preview a request or run a trusted local stdin/stdout adapter once."""
import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[4]))
from studio import STATE, identifier, read_text


def cli_command():
    """Read an operator-supplied argv. Ticket text never becomes a command."""
    try:
        argv = json.loads(os.environ.get("STUDIO_CLI_ARGV", ""))
    except json.JSONDecodeError:
        raise ValueError("请将 STUDIO_CLI_ARGV 设为本机已授权程序的 JSON 参数数组") from None
    if not isinstance(argv, list) or not argv or not all(isinstance(s, str) and s and "\0" not in s for s in argv):
        raise ValueError("命令需要非空字符串数组")
    binary = Path(argv[0])
    if not binary.is_absolute() or not binary.is_file() or binary.suffix.lower() in (".bat", ".cmd"):
        raise ValueError("请使用可执行程序的绝对路径，不支持批处理")
    return argv


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ticket", type=identifier)
    parser.add_argument("request", type=Path)
    target = parser.add_mutually_exclusive_group()
    target.add_argument("--adapter", type=Path, help="trusted standalone Python wrapper")
    target.add_argument("--cli", action="store_true", help="trusted stdin/stdout CLI via STUDIO_CLI_ARGV")
    parser.add_argument("--run", action="store_true")
    parser.add_argument("--timeout", type=int, default=120)
    args = parser.parse_args()
    request = read_text(args.request).encode("utf-8")
    if len(request) > 24000 or args.timeout < 1:
        parser.error("请求超过 24000 字节或超时值无效")
    if args.cli:
        try:
            command = cli_command()
        except ValueError as exc:
            parser.error(str(exc))
    elif args.adapter and args.adapter.is_file() and args.adapter.suffix == ".py":
        command = [sys.executable, "-I", "-B", str(args.adapter.resolve())]
    elif args.run:
        parser.error("请选择已审核的适配器或命令行入口")
    if not args.run:
        print(request.decode("utf-8"))
        return
    folder = STATE / "calls" / args.ticket.lower()
    folder.mkdir(parents=True, exist_ok=False)
    (folder / "request.txt").write_bytes(request)
    record = {"ticket": args.ticket, "adapter": "cli" if args.cli else args.adapter.name, "state": "started"}
    log = folder / "receipt.json"
    log.write_text(json.dumps(record), encoding="utf-8")
    try:
        with tempfile.TemporaryDirectory() as work:
            run = subprocess.run(command, shell=False,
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
    sys.stdout.reconfigure(encoding="utf-8")
    main()
