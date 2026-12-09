import json
import os
import stat
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
SCRIPT = REPO / "overlay/alarm/.local/bin/duo-factory-reset"


def _setup(tmp_path, cli_reply='{"ok": true}'):
    lock_conf = tmp_path / "lock.conf"
    lock_conf.write_text("suspend_after=42\npattern_invisible=1\n")
    shell_json = tmp_path / "shell.json"
    shell_json.write_text(json.dumps({"idle": {"lock": 0, "screensaver": 0}, "other": 1}))
    calls = tmp_path / "calls.log"
    stub = tmp_path / "duo-pattern-stub"
    stub.write_text(f'#!/bin/sh\necho "$@" >> "{calls}"\nprintf \'%s\\n\' \'{cli_reply}\'\n')
    stub.chmod(stub.stat().st_mode | stat.S_IEXEC)
    wrapper = tmp_path / "sudo-wrap"
    wrapper.write_text('#!/bin/sh\nexec "$@"\n')
    wrapper.chmod(wrapper.stat().st_mode | stat.S_IEXEC)
    env = {
        **os.environ,
        "DUO_LOCK_CONF": str(lock_conf),
        "DUO_SHELL_JSON": str(shell_json),
        "DUO_PATTERN_CLI": str(stub),
        "DUO_SUDO": str(wrapper),
    }
    return lock_conf, shell_json, calls, env


def _run(env, args, stdin=""):
    return subprocess.run(
        ["bash", str(SCRIPT), *args],
        input=stdin, capture_output=True, text=True, env=env, timeout=30,
    )


def test_settings_reset_restores_defaults(tmp_path):
    lock_conf, shell_json, calls, env = _setup(tmp_path)
    r = _run(env, ["--settings", "--yes"])
    assert r.returncode == 0, r.stderr
    assert calls.read_text().strip() == "reset"
    assert "suspend_after=300" in lock_conf.read_text()
    assert "pattern_invisible=0" in lock_conf.read_text()
    data = json.loads(shell_json.read_text())
    assert data["idle"] == {"lock": 300, "screensaver": 150}
    assert data["other"] == 1
    backups = list(tmp_path.glob("*.bak-factory-*"))
    assert len(backups) == 2


def test_settings_reset_requires_typed_confirmation(tmp_path):
    lock_conf, shell_json, calls, env = _setup(tmp_path)
    before = lock_conf.read_text()
    r = _run(env, ["--settings"], stdin="nope\n")
    assert r.returncode != 0
    assert lock_conf.read_text() == before
    assert not calls.exists()


def test_settings_reset_aborts_when_pattern_reset_fails(tmp_path):
    lock_conf, shell_json, calls, env = _setup(
        tmp_path, cli_reply='{"ok": false, "error": "root only"}'
    )
    before = lock_conf.read_text()
    r = _run(env, ["--settings", "--yes"])
    assert r.returncode != 0
    assert lock_conf.read_text() == before


def test_user_wipe_not_implemented(tmp_path):
    _, _, _, env = _setup(tmp_path)
    r = _run(env, ["--user", "--yes"])
    assert r.returncode != 0
    assert "not implemented" in (r.stdout + r.stderr)
