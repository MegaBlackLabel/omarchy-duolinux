import json
import subprocess
import sys
import threading

from pathlib import Path

from duo_pattern.server import PatternServer
from duo_pattern.store import PatternStore


def _serve(socket_path, store_path):
    server = PatternServer(str(socket_path), PatternStore(store_path))
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server


def test_client_persistent(tmp_path):
    socket_path = tmp_path / "duo-pattern.sock"
    store_path = tmp_path / "pattern.json"
    server = _serve(socket_path, store_path)
    try:
        proc = subprocess.Popen(
            [sys.executable, "-m", "duo_pattern.client_main"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
            env={
                "DUO_PATTERN_SOCKET": str(socket_path),
                "PATH": "/usr/bin:/bin",
                "PYTHONPATH": str(Path(__file__).resolve().parents[1] / "src"),
            },
        )
        try:
            for _ in range(2):
                proc.stdin.write(json.dumps({"op": "status"}) + "\n")
                proc.stdin.flush()
                line = proc.stdout.readline()
                assert line, "persistent client exited after first reply"
                assert json.loads(line) == {"pattern": False, "locked": 0, "prev_fails": 0}
            assert proc.poll() is None, "persistent client should stay alive"
        finally:
            proc.stdin.close()
            proc.wait(timeout=5)
    finally:
        server.shutdown()
        server.server_close()


def test_cli_change(tmp_path, monkeypatch, capsys):
    import io

    from duo_pattern import cli

    socket_path = tmp_path / "duo-pattern.sock"
    store_path = tmp_path / "pattern.json"
    server = _serve(socket_path, store_path)
    try:
        PatternStore(store_path).set_pattern("1-2-3-6-9-8")
        monkeypatch.setattr(cli, "SOCKET", str(socket_path))
        monkeypatch.setattr("sys.stdin", io.StringIO("1-2-3-6-9-8\n2-4-6-8-9-7\n"))
        assert cli.main(["change"]) == 0
        assert json.loads(capsys.readouterr().out) == {"ok": True}
        assert PatternStore(store_path).verify("2-4-6-8-9-7") == {"ok": True}
    finally:
        server.shutdown()
        server.server_close()
