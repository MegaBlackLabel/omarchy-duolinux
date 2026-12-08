import json

import pytest

from duo_pattern.store import PatternStore, PatternError


class Clock:
    def __init__(self, t=1000.0):
        self.t = t

    def __call__(self):
        return self.t


def store(tmp_path, clock=None):
    clock = clock or Clock()
    return PatternStore(tmp_path / "pattern", clock=clock)


def test_set_then_verify_ok(tmp_path):
    s = store(tmp_path)
    s.set_pattern("1-2-3-6")
    assert s.verify("1-2-3-6") == {"ok": True}


def test_verify_wrong_fails(tmp_path):
    s = store(tmp_path)
    s.set_pattern("1-2-3-6")
    assert s.verify("1-2-3-9") == {"ok": False, "remaining": 4}


def test_five_failures_lock_30s(tmp_path):
    clock = Clock()
    s = store(tmp_path, clock)
    s.set_pattern("1-2-3-6")
    for _ in range(4):
        assert s.verify("9-8-7-6") == {"ok": False, "remaining": 5 - _ - 1}
    assert s.verify("9-8-7-6") == {"ok": False, "locked": 30}
    assert s.verify("1-2-3-6") == {"ok": False, "locked": 30}
    clock.t += 31
    assert s.verify("1-2-3-6") == {"ok": True}


def test_lockout_escalates(tmp_path):
    clock = Clock()
    s = store(tmp_path, clock)
    s.set_pattern("1-2-3-6")
    for _ in range(4):
        s.verify("9-8-7-6")
    assert s.verify("9-8-7-6") == {"ok": False, "locked": 30}
    clock.t += 30
    for _ in range(4):
        assert "locked" not in s.verify("9-8-7-6")
    assert s.verify("9-8-7-6") == {"ok": False, "locked": 60}


def test_success_resets_failures(tmp_path):
    clock = Clock()
    s = store(tmp_path, clock)
    s.set_pattern("1-2-3-6")
    s.verify("9-8-7-6")
    s.verify("9-8-7-6")
    assert s.verify("1-2-3-6") == {"ok": True}
    for _ in range(4):
        r = s.verify("9-8-7-6")
        assert r.get("ok") is False and "locked" not in r


def test_verify_without_pattern(tmp_path):
    s = store(tmp_path)
    assert s.verify("1-2-3-6") == {"ok": False, "no_pattern": True}


def test_set_requires_min_four_dots(tmp_path):
    s = store(tmp_path)
    with pytest.raises(PatternError):
        s.set_pattern("1-2-3")
    with pytest.raises(PatternError):
        s.set_pattern("1-2-3-1")
    with pytest.raises(PatternError):
        s.set_pattern("1-2-9-9")
    with pytest.raises(PatternError):
        s.set_pattern("")


def test_set_existing_requires_force(tmp_path):
    s = store(tmp_path)
    s.set_pattern("1-2-3-6")
    with pytest.raises(PatternError):
        s.set_pattern("1-2-3-4")
    s.set_pattern("1-2-3-4", force=True)
    assert s.verify("1-2-3-4") == {"ok": True}


def test_status(tmp_path):
    s = store(tmp_path)
    assert s.status() == {"pattern": False, "locked": 0}
    s.set_pattern("1-2-3-6")
    assert s.status()["pattern"] is True


def test_state_is_atomic_and_private(tmp_path):
    s = store(tmp_path)
    s.set_pattern("1-2-3-6")
    path = tmp_path / "pattern"
    assert path.stat().st_mode & 0o777 == 0o600
    data = json.loads(path.read_text())
    assert "argon2" in data["hash"]
