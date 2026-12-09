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
    s.set_pattern("1-2-3-6-9-8")
    assert s.verify("1-2-3-6-9-8") == {"ok": True}


def test_verify_wrong_fails(tmp_path):
    s = store(tmp_path)
    s.set_pattern("1-2-3-6-9-8")
    assert s.verify("1-2-3-9") == {"ok": False, "remaining": 4}


def test_five_failures_lock_30s(tmp_path):
    clock = Clock()
    s = store(tmp_path, clock)
    s.set_pattern("1-2-3-6-9-8")
    for _ in range(4):
        assert s.verify("9-8-7-6") == {"ok": False, "remaining": 5 - _ - 1}
    assert s.verify("9-8-7-6") == {"ok": False, "locked": 30}
    assert s.verify("1-2-3-6-9-8") == {"ok": False, "locked": 30}
    clock.t += 31
    assert s.verify("1-2-3-6-9-8") == {"ok": True}


def test_lockout_escalates(tmp_path):
    clock = Clock()
    s = store(tmp_path, clock)
    s.set_pattern("1-2-3-6-9-8")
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
    s.set_pattern("1-2-3-6-9-8")
    s.verify("9-8-7-6")
    s.verify("9-8-7-6")
    assert s.verify("1-2-3-6-9-8") == {"ok": True}
    for _ in range(4):
        r = s.verify("9-8-7-6")
        assert r.get("ok") is False and "locked" not in r


def test_verify_without_pattern(tmp_path):
    s = store(tmp_path)
    assert s.verify("1-2-3-6") == {"ok": False, "no_pattern": True}


def test_set_requires_min_six_dots(tmp_path):
    s = store(tmp_path)
    with pytest.raises(PatternError):
        s.set_pattern("1-2-3")
    with pytest.raises(PatternError):
        s.set_pattern("1-2-3-4")
    with pytest.raises(PatternError):
        s.set_pattern("1-2-3-4-5")
    with pytest.raises(PatternError):
        s.set_pattern("1-2-9-9-8-7")
    with pytest.raises(PatternError):
        s.set_pattern("")
    s.set_pattern("1-2-3-4-5-6")


def test_set_existing_requires_force(tmp_path):
    s = store(tmp_path)
    s.set_pattern("1-2-3-6-9-8")
    with pytest.raises(PatternError):
        s.set_pattern("1-2-3-4-5-6")
    s.set_pattern("1-2-3-4-5-6", force=True)
    assert s.verify("1-2-3-4-5-6") == {"ok": True}


def test_status(tmp_path):
    s = store(tmp_path)
    assert s.status() == {"pattern": False, "locked": 0, "prev_fails": 0}
    s.set_pattern("1-2-3-6-9-8")
    assert s.status()["pattern"] is True


def test_state_is_atomic_and_private(tmp_path):
    s = store(tmp_path)
    s.set_pattern("1-2-3-6-9-8")
    path = tmp_path / "pattern"
    assert path.stat().st_mode & 0o777 == 0o600
    data = json.loads(path.read_text())
    assert "argon2" in data["hash"]


def test_status_reports_prev_fails(tmp_path):
    s = store(tmp_path)
    s.set_pattern("1-2-3-6-9-8")
    assert s.status()["prev_fails"] == 0
    s.verify("9-8-7-5")
    s.verify("9-8-7-5")
    assert s.status()["prev_fails"] == 0
    assert s.verify("1-2-3-6-9-8") == {"ok": True}
    assert s.status()["prev_fails"] == 2
    assert s.verify("1-2-3-6-9-8") == {"ok": True}
    assert s.status()["prev_fails"] == 0


def test_verify_accepts_legacy_short_pattern(tmp_path):
    from duo_pattern.sodium import hash_pattern

    s = store(tmp_path)
    s._save({"v": 1, "hash": hash_pattern("1-2-3-6"), "fails": 0, "locked_until": 0})
    assert s.verify("1-2-3-6") == {"ok": True}


def test_change_replaces_pattern(tmp_path):
    s = store(tmp_path)
    s.set_pattern("1-2-3-6-9-8")
    assert s.change("1-2-3-6-9-8", "9-8-7-4-5-6") == {"ok": True}
    assert s.verify("1-2-3-6-9-8")["ok"] is False
    assert s.verify("9-8-7-4-5-6") == {"ok": True}


def test_change_wrong_current_counts_toward_lockout(tmp_path):
    s = store(tmp_path)
    s.set_pattern("1-2-3-6-9-8")
    assert s.change("9-8-7-5-4-3", "2-4-6-8-9-7") == {"ok": False, "remaining": 4}
    assert s.verify("1-2-3-6-9-8") == {"ok": True}


def test_change_without_pattern(tmp_path):
    s = store(tmp_path)
    assert s.change("1-2-3-6-9-8", "9-8-7-4-5-6") == {"ok": False, "no_pattern": True}


def test_change_rejects_short_new_without_counting(tmp_path):
    s = store(tmp_path)
    s.set_pattern("1-2-3-6-9-8")
    r = s.change("1-2-3-6-9-8", "1-2-3-4-5")
    assert r["ok"] is False and "error" in r
    assert s.verify("9-8-7-5") == {"ok": False, "remaining": 4}
    assert s.verify("1-2-3-6-9-8") == {"ok": True}


def test_change_blocked_during_lockout(tmp_path):
    clock = Clock()
    s = store(tmp_path, clock)
    s.set_pattern("1-2-3-6-9-8")
    for _ in range(5):
        s.verify("9-8-7-5")
    r = s.change("1-2-3-6-9-8", "9-8-7-4-5-6")
    assert r["ok"] is False and r["locked"] == 30
