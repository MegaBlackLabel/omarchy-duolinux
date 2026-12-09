"""Pattern state, Argon2id hashing and the daemon-side rate limit."""
import json
import math
import os
import time
from pathlib import Path

from .sodium import hash_pattern, verify_pattern

LOCKOUT_STEP = 30
LOCKOUT_CAP = 300
FAILS_PER_LOCK = 5
SET_MIN_DOTS = 6


class PatternError(ValueError):
    pass


def validate(pattern: str, min_dots: int = 4) -> str:
    parts = pattern.split("-") if pattern else []
    if not min_dots <= len(parts) <= 9:
        raise PatternError(f"pattern needs {min_dots} to 9 dots")
    if any(len(p) != 1 or p not in "123456789" for p in parts):
        raise PatternError("dots are 1..9")
    if len(set(parts)) != len(parts):
        raise PatternError("a dot cannot repeat")
    return "-".join(parts)


class PatternStore:
    def __init__(self, path, clock=time.time):
        self.path = Path(path)
        self.clock = clock

    def _load(self):
        try:
            return json.loads(self.path.read_text())
        except FileNotFoundError:
            return None

    def _save(self, data):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.path.with_name(self.path.name + ".tmp")
        tmp.write_text(json.dumps(data))
        os.chmod(tmp, 0o600)
        os.replace(tmp, self.path)

    def _locked(self, data) -> int:
        remaining = data.get("locked_until", 0) - self.clock()
        return max(0, math.ceil(remaining))

    def set_pattern(self, pattern: str, force: bool = False):
        pattern = validate(pattern, min_dots=SET_MIN_DOTS)
        data = self._load()
        if data is not None and not force:
            raise PatternError("pattern already set")
        self._save({"v": 1, "hash": hash_pattern(pattern), "fails": 0, "prev_fails": 0, "locked_until": 0})

    def status(self):
        data = self._load()
        if data is None:
            return {"pattern": False, "locked": 0, "prev_fails": 0}
        return {"pattern": True, "locked": self._locked(data), "prev_fails": int(data.get("prev_fails", 0))}

    def _record_failure(self, data):
        data["fails"] = int(data.get("fails", 0)) + 1
        if data["fails"] % FAILS_PER_LOCK == 0:
            step = data["fails"] // FAILS_PER_LOCK
            lockout = min(LOCKOUT_STEP * 2 ** (step - 1), LOCKOUT_CAP)
            data["locked_until"] = self.clock() + lockout
            self._save(data)
            return {"ok": False, "locked": lockout}
        self._save(data)
        return {"ok": False, "remaining": FAILS_PER_LOCK - data["fails"] % FAILS_PER_LOCK}

    def verify(self, pattern: str):
        data = self._load()
        if data is None:
            return {"ok": False, "no_pattern": True}
        locked = self._locked(data)
        if locked:
            return {"ok": False, "locked": locked}
        if verify_pattern(data["hash"], pattern):
            data["prev_fails"] = int(data.get("fails", 0))
            data["fails"] = 0
            data["locked_until"] = 0
            self._save(data)
            return {"ok": True}
        return self._record_failure(data)

    def change(self, current: str, new_pattern: str):
        data = self._load()
        if data is None:
            return {"ok": False, "no_pattern": True}
        locked = self._locked(data)
        if locked:
            return {"ok": False, "locked": locked}
        try:
            new_pattern = validate(new_pattern, min_dots=SET_MIN_DOTS)
        except PatternError as error:
            return {"ok": False, "error": str(error)}
        if verify_pattern(data["hash"], current):
            data["prev_fails"] = int(data.get("fails", 0))
            data["fails"] = 0
            data["locked_until"] = 0
            data["hash"] = hash_pattern(new_pattern)
            self._save(data)
            return {"ok": True}
        return self._record_failure(data)
