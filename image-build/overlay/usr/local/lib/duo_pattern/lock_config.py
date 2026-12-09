"""Duo lock settings reader/writer shared by the settings panel.

Owns two user-level files:
- ~/.config/duo/lock.conf  (key=value lines, also sourced by duo-power-button)
- ~/.config/omarchy/shell.json  (idle.lock / idle.screensaver seconds)
"""
import argparse
import json
import sys
from pathlib import Path

LOCK_CONF_DEFAULT = Path.home() / ".config/duo/lock.conf"
SHELL_JSON_DEFAULT = Path.home() / ".config/omarchy/shell.json"

DEFAULTS = {
    "suspend_after": 300,
    "pattern_invisible": 0,
    "idle_lock": 300,
    "idle_screensaver": 150,
}

INT_RANGES = {
    "suspend_after": (0, 86400),
    "pattern_invisible": (0, 1),
    "idle_lock": (0, 86400),
    "idle_screensaver": (0, 86400),
}


class ConfigError(ValueError):
    pass


def _read_lock_conf(path):
    values = dict(DEFAULTS)
    try:
        lines = Path(path).read_text().splitlines()
    except FileNotFoundError:
        return values
    for line in lines:
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, raw = line.partition("=")
        key = key.strip()
        if key in ("suspend_after", "pattern_invisible"):
            try:
                values[key] = int(raw.strip())
            except ValueError:
                pass
    return values


def _read_shell_idle(path):
    values = {"idle_lock": DEFAULTS["idle_lock"], "idle_screensaver": DEFAULTS["idle_screensaver"]}
    try:
        data = json.loads(Path(path).read_text())
    except (FileNotFoundError, ValueError):
        return values
    idle = data.get("idle") or {}
    for json_key, name in (("lock", "idle_lock"), ("screensaver", "idle_screensaver")):
        if isinstance(idle.get(json_key), int):
            values[name] = idle[json_key]
    return values


def get_config(lock_conf=LOCK_CONF_DEFAULT, shell_json=SHELL_JSON_DEFAULT):
    values = _read_lock_conf(lock_conf)
    values.update(_read_shell_idle(shell_json))
    return {key: values[key] for key in DEFAULTS}


def _validate(key, raw_value):
    if key not in INT_RANGES:
        raise ConfigError(f"unknown key: {key}")
    try:
        value = int(raw_value)
    except (TypeError, ValueError):
        raise ConfigError(f"{key} needs an integer, got {raw_value!r}") from None
    lo, hi = INT_RANGES[key]
    if not lo <= value <= hi:
        raise ConfigError(f"{key} must be {lo}..{hi}, got {value}")
    return value


def _write_lock_conf(path, key, value):
    path = Path(path)
    try:
        lines = path.read_text().splitlines()
    except FileNotFoundError:
        lines = []
    prefix = key + "="
    for i, line in enumerate(lines):
        if line.strip().startswith(prefix):
            lines[i] = prefix + str(value)
            break
    else:
        lines.append(prefix + str(value))
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("\n".join(lines) + "\n")


def _write_shell_idle(path, key, value):
    path = Path(path)
    try:
        data = json.loads(path.read_text())
    except (FileNotFoundError, ValueError):
        data = {}
    idle = data.setdefault("idle", {})
    json_key = "lock" if key == "idle_lock" else "screensaver"
    idle[json_key] = value
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, indent=2) + "\n")


def set_config(lock_conf, shell_json, key, raw_value):
    value = _validate(key, raw_value)
    if key in ("suspend_after", "pattern_invisible"):
        _write_lock_conf(lock_conf, key, value)
    else:
        _write_shell_idle(shell_json, key, value)
    return get_config(lock_conf, shell_json)


def main(argv=None):
    parser = argparse.ArgumentParser(prog="duo-lock-config")
    parser.add_argument("--lock-conf", default=str(LOCK_CONF_DEFAULT))
    parser.add_argument("--shell-json", default=str(SHELL_JSON_DEFAULT))
    sub = parser.add_subparsers(dest="op", required=True)
    sub.add_parser("get")
    set_cmd = sub.add_parser("set")
    set_cmd.add_argument("key")
    set_cmd.add_argument("value")
    args = parser.parse_args(argv)
    try:
        if args.op == "get":
            print(json.dumps(get_config(args.lock_conf, args.shell_json)))
        else:
            print(json.dumps(set_config(args.lock_conf, args.shell_json, args.key, args.value)))
    except ConfigError as error:
        print(json.dumps({"ok": False, "error": str(error)}))
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
