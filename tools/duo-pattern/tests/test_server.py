import json
import os
import threading

from duo_pattern.client import request
from duo_pattern.server import PatternServer
from duo_pattern.store import PatternStore


def serve(tmp_path, store, root_uid=None):
    path = str(tmp_path / "sock")
    server = PatternServer(path, store, root_uid=os.getuid() if root_uid is None else root_uid)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return path, server


def test_verify_roundtrip(tmp_path):
    store = PatternStore(tmp_path / "pattern")
    store.set_pattern("1-2-3-6-9-8")
    path, server = serve(tmp_path, store)
    try:
        assert request(path, {"op": "verify", "pattern": "1-2-3-6-9-8"}) == {"ok": True}
        assert request(path, {"op": "verify", "pattern": "9-8-7-6"}) == {"ok": False, "remaining": 4}
        assert request(path, {"op": "status"})["pattern"] is True
    finally:
        server.shutdown()


def test_bootstrap_set_when_no_pattern(tmp_path):
    store = PatternStore(tmp_path / "pattern")
    path, server = serve(tmp_path, store, root_uid=99999)
    try:
        assert request(path, {"op": "set", "pattern": "1-2-3-6-9-8"}) == {"ok": True}
        assert request(path, {"op": "verify", "pattern": "1-2-3-6-9-8"}) == {"ok": True}
    finally:
        server.shutdown()


def test_set_existing_needs_root(tmp_path):
    store = PatternStore(tmp_path / "pattern")
    store.set_pattern("1-2-3-6-9-8")
    path, server = serve(tmp_path, store, root_uid=99999)
    try:
        assert request(path, {"op": "set", "pattern": "1-2-3-4-5-6"})["ok"] is False
        assert request(path, {"op": "set", "pattern": "1-2-3-4-5-6", "force": True})["ok"] is False
        assert request(path, {"op": "reset"})["ok"] is False
        assert request(path, {"op": "verify", "pattern": "1-2-3-6-9-8"}) == {"ok": True}
    finally:
        server.shutdown()


def test_root_can_force_set_and_reset(tmp_path):
    store = PatternStore(tmp_path / "pattern")
    store.set_pattern("1-2-3-6-9-8")
    path, server = serve(tmp_path, store, root_uid=os.getuid())
    try:
        assert request(path, {"op": "set", "pattern": "1-2-3-4-5-6", "force": True}) == {"ok": True}
        assert request(path, {"op": "verify", "pattern": "1-2-3-4-5-6"}) == {"ok": True}
        assert request(path, {"op": "reset"}) == {"ok": True}
        assert request(path, {"op": "status"})["pattern"] is False
    finally:
        server.shutdown()


def test_change_roundtrip(tmp_path):
    store = PatternStore(tmp_path / "pattern")
    store.set_pattern("1-2-3-6-9-8")
    path, server = serve(tmp_path, store)
    try:
        assert request(path, {"op": "change", "current": "9-8-7-5-4-3", "pattern": "2-4-6-8-9-7"}) == {"ok": False, "remaining": 4}
        assert request(path, {"op": "change", "current": "1-2-3-6-9-8", "pattern": "2-4-6-8-9-7"}) == {"ok": True}
        assert request(path, {"op": "verify", "pattern": "2-4-6-8-9-7"}) == {"ok": True}
    finally:
        server.shutdown()
