"""Persistent stdin/stdout client: one JSON request per line, one reply per line.

The lock UI spawns this once and keeps it alive, reusing it for every
verify/status/set instead of paying a Python startup per request.
"""

import json
import os
import sys

from .client import request

SOCKET = os.environ.get("DUO_PATTERN_SOCKET", "/run/duo-pattern.sock")


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            payload = json.loads(line)
        except ValueError:
            payload = {}
        try:
            reply = request(SOCKET, payload)
        except OSError as error:
            reply = {"ok": False, "error": str(error)}
        print(json.dumps(reply), flush=True)


if __name__ == "__main__":
    main()
