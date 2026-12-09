import json

import pytest

from duo_pattern.lock_config import (
    ConfigError,
    get_config,
    set_config,
)


def _files(tmp_path):
    lock_conf = tmp_path / "lock.conf"
    lock_conf.write_text(
        "# duo.lock settings (sourced by duo-power-button)\n"
        "suspend_after=42\n"
        "pattern_invisible=1\n"
        "other_key=keepme\n"
    )
    shell_json = tmp_path / "shell.json"
    shell_json.write_text(json.dumps({"idle": {"lock": 0, "screens separate": 0}, "x": 1}).replace("screens separate", "screensaver"))
    return lock_conf, shell_json


def test_get_reads_both_files(tmp_path):
    lock_conf, shell_json = _files(tmp_path)
    cfg = get_config(lock_conf, shell_json)
    assert cfg == {
        "suspend_after": 42,
        "pattern_invisible": 1,
        "idle_lock": 0,
        "idle_screensaver": 0,
    }


def test_get_defaults_when_missing(tmp_path):
    cfg = get_config(tmp_path / "nope.conf", tmp_path / "nope.json")
    assert cfg == {
        "suspend_after": 300,
        "pattern_invisible": 0,
        "idle_lock": 300,
        "idle_screensaver": 150,
    }


def test_set_lock_conf_preserves_other_lines(tmp_path):
    lock_conf, shell_json = _files(tmp_path)
    set_config(lock_conf, shell_json, "pattern_invisible", "0")
    text = lock_conf.read_text()
    assert "pattern_invisible=0" in text
    assert "suspend_after=42" in text
    assert "other_key=keepme" in text
    assert "# duo.lock settings" in text


def test_set_appends_missing_key(tmp_path):
    lock_conf, shell_json = _files(tmp_path)
    lock_conf.write_text("suspend_after=42\n")
    set_config(lock_conf, shell_json, "pattern_invisible", "1")
    assert "pattern_invisible=1" in lock_conf.read_text()


def test_set_shell_idle_preserves_other_keys(tmp_path):
    lock_conf, shell_json = _files(tmp_path)
    set_config(lock_conf, shell_json, "idle_lock", "600")
    data = json.loads(shell_json.read_text())
    assert data["idle"]["lock"] == 600
    assert data["x"] == 1


def test_set_validates_values(tmp_path):
    lock_conf, shell_json = _files(tmp_path)
    with pytest.raises(ConfigError):
        set_config(lock_conf, shell_json, "pattern_invisible", "2")
    with pytest.raises(ConfigError):
        set_config(lock_conf, shell_json, "suspend_after", "-1")
    with pytest.raises(ConfigError):
        set_config(lock_conf, shell_json, "suspend_after", "abc")
    with pytest.raises(ConfigError):
        set_config(lock_conf, shell_json, "idle_lock", "99999999")
    with pytest.raises(ConfigError):
        set_config(lock_conf, shell_json, "unknown_key", "1")
