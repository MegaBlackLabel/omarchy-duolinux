#!/bin/bash
# Tests for overlay/alarm/.local/bin/duo-lock-after-resume:
# - already secure      -> exit 0 without calling upstream
# - upstream exit 0     -> exit 0 after exactly one upstream call (latch)
# - upstream always fails -> 4 attempts, exit 1
# - concurrent instance -> flock makes the second exit 0 immediately
set -u
cd "$(dirname "$0")/.."
SCRIPT="overlay/alarm/.local/bin/duo-lock-after-resume"

command -v jq >/dev/null || { echo "SKIP: jq not available on this host"; exit 0; }

STUB=$(mktemp -d)
trap 'rm -rf "$STUB"' EXIT
export CALL_LOG="$STUB/calls.log"
export SECURE_FILE="$STUB/secure"
export XDG_RUNTIME_DIR="$STUB/xdg"
mkdir -p "$XDG_RUNTIME_DIR"

cat >"$STUB/omarchy-shell" <<'EOF'
#!/bin/bash
if [ "$(cat "$SECURE_FILE" 2>/dev/null)" = "true" ]; then
  echo '{"secure":true}'
else
  echo '{"secure":false}'
fi
EOF

cat >"$STUB/omarchy-system-sleep-lock" <<'EOF'
#!/bin/bash
echo call >>"$CALL_LOG"
case "${UPSTREAM_MODE:-exit0}" in
  exit0) [ "${SECURE_AFTER:-}" = "1" ] && echo true >"$SECURE_FILE"; exit 0 ;;
  exit1) exit 1 ;;
  sleep5) sleep 5; exit 0 ;;
esac
EOF
chmod +x "$STUB/omarchy-shell" "$STUB/omarchy-system-sleep-lock"
export PATH="$STUB:$PATH"

fail=0

# Case A: already secure -> no upstream call, exit 0.
echo true >"$SECURE_FILE"
: >"$CALL_LOG"
UPSTREAM_MODE=exit1 timeout 15 bash "$SCRIPT" >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 0 ] && [ ! -s "$CALL_LOG" ]; then
  echo "PASS: already secure exits 0 without calling upstream"
else
  echo "FAIL: already-secure rc=$rc calls=$(wc -l <"$CALL_LOG")"
  fail=1
fi

# Case B: not secure, upstream exits 0 -> exactly one call, exit 0.
echo false >"$SECURE_FILE"
: >"$CALL_LOG"
SECURE_AFTER=1 UPSTREAM_MODE=exit0 timeout 15 bash "$SCRIPT" >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 0 ] && [ "$(wc -l <"$CALL_LOG")" -eq 1 ]; then
  echo "PASS: upstream exit 0 latches after one call"
else
  echo "FAIL: upstream-latch rc=$rc calls=$(wc -l <"$CALL_LOG")"
  fail=1
fi

# Case C: upstream always fails -> 4 attempts, exit 1.
echo false >"$SECURE_FILE"
: >"$CALL_LOG"
UPSTREAM_MODE=exit1 timeout 60 bash "$SCRIPT" >/dev/null 2>&1
rc=$?
if [ "$rc" -eq 1 ] && [ "$(wc -l <"$CALL_LOG")" -eq 4 ]; then
  echo "PASS: persistent failure retries 4 times then exits 1"
else
  echo "FAIL: persistent-failure rc=$rc calls=$(wc -l <"$CALL_LOG")"
  fail=1
fi

# Case D: concurrent instance is flock-blocked and exits 0 immediately.
echo false >"$SECURE_FILE"
: >"$CALL_LOG"
UPSTREAM_MODE=sleep5 timeout 20 bash "$SCRIPT" >/dev/null 2>&1 &
first=$!
sleep 1
start=$(date +%s)
UPSTREAM_MODE=sleep5 timeout 10 bash "$SCRIPT" >/dev/null 2>&1
rc=$?
elapsed=$(( $(date +%s) - start ))
wait "$first"
if [ "$rc" -eq 0 ] && [ "$elapsed" -lt 4 ] && [ "$(wc -l <"$CALL_LOG")" -eq 1 ]; then
  echo "PASS: concurrent instance exits 0 immediately via flock"
else
  echo "FAIL: flock case rc=$rc elapsed=${elapsed}s calls=$(wc -l <"$CALL_LOG")"
  fail=1
fi

exit "$fail"
