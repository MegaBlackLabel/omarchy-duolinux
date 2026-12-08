"""Read one JSON request on stdin, send it to the daemon, print the reply."""
import json
import sys

from .client import request

SOCKET = "/run/duo-pattern.sock"


def main():
    payload = json.loads(sys.stdin.readline() or "{}")
    try:
        reply = request(SOCKET, payload)
    except OSError as error:
        reply = {"ok": False, "error": str(error)}
    print(json.dumps(reply))
