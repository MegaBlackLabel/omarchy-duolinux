"""Root CLI: duo-pattern set|change|reset|status."""
import argparse
import json
import sys

from .client import request

SOCKET = "/run/duo-pattern.sock"


def main(argv=None):
    parser = argparse.ArgumentParser(prog="duo-pattern")
    sub = parser.add_subparsers(dest="op", required=True)
    set_cmd = sub.add_parser("set")
    set_cmd.add_argument("--force", action="store_true")
    sub.add_parser("change")
    sub.add_parser("reset")
    sub.add_parser("status")
    args = parser.parse_args(argv)

    payload = {"op": args.op}
    if args.op == "set":
        payload["pattern"] = sys.stdin.readline().strip()
        payload["force"] = args.force
    if args.op == "change":
        payload["current"] = sys.stdin.readline().strip()
        payload["pattern"] = sys.stdin.readline().strip()
    try:
        reply = request(SOCKET, payload)
    except OSError as error:
        print(json.dumps({"ok": False, "error": str(error)}))
        return 1
    print(json.dumps(reply))
    return 0 if reply.get("ok") or args.op == "status" else 1
