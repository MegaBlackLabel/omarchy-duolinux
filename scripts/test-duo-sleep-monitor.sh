#!/bin/bash
# Regression test for overlay/alarm/.local/bin/duo-sleep-monitor.
#
# gdbus monitor prints one line per signal with the arguments inline,
# including a trailing comma for one-element GVariant tuples:
#   /org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)
# Two parser bugs this guards against:
# 1. expecting the boolean on the NEXT line (never fired), and
# 2. matching "(true)" exactly (misses "(true,)").
# It also covers the (false) resume backstop, the secure watcher spawn,
# and the legacy two-line armed fallback. HOME is stubbed so the
# $HOME/.local/bin spawns hit logging stubs.
set -u
cd "$(dirname "$0")/.."
MONITOR="overlay/alarm/.local/bin/duo-sleep-monitor"

STUB=$(mktemp -d)
trap 'rm -rf "$STUB"' EXIT
export LOCK_LOG="$STUB/lock.log"
export BACKSTOP_LOG="$STUB/backstop.log"
export WAIT_LOG="$STUB/wait.log"
STUBHOME="$STUB/home"
mkdir -p "$STUBHOME/.local/bin"

cat >"$STUB/gdbus" <<'EOF'
#!/bin/bash
cat "$GDBUS_STUB_OUTPUT"
EOF

cat >"$STUB/systemd-inhibit" <<'EOF'
#!/bin/bash
# Args end with: <script> --inner  (run the script's inner mode directly)
eval "script=\${$(( $# - 1 ))}"
exec bash "$script" --inner
EOF

cat >"$STUB/systemd-run" <<'EOF'
#!/bin/bash
# Skip options, honor --setenv, then exec the command.
while [ $# -gt 0 ]; do
  case "$1" in
    --setenv=*) export "${1#--setenv=}"; shift ;;
    --user|--collect|--no-block|--wait) shift ;;
    --unit=*) shift ;;
    --on-active=*) shift ;;
    *) break ;;
  esac
done
exec "$@"
EOF

cat >"$STUB/omarchy-system-sleep-lock" <<'EOF'
#!/bin/bash
echo locked >>"$LOCK_LOG"
EOF

cat >"$STUBHOME/.local/bin/duo-lock-after-resume" <<'EOF'
#!/bin/bash
echo backstop >>"$BACKSTOP_LOG"
EOF

cat >"$STUBHOME/.local/bin/duo-lock-wait-secure" <<'EOF'
#!/bin/bash
echo wait >>"$WAIT_LOG"
EOF
chmod +x "$STUB/gdbus" "$STUB/systemd-inhibit" "$STUB/systemd-run" \
  "$STUB/omarchy-system-sleep-lock" "$STUBHOME/.local/bin/duo-lock-after-resume" \
  "$STUBHOME/.local/bin/duo-lock-wait-secure"
export PATH="$STUB:$PATH"
export HOME="$STUBHOME"

fail=0
run_case() {
  # $1 = output file; runs the monitor with stubbed gdbus output
  : >"$LOCK_LOG"
  : >"$BACKSTOP_LOG"
  : >"$WAIT_LOG"
  GDBUS_STUB_OUTPUT="$1" timeout 10 bash "$MONITOR" >/dev/null 2>&1
  sleep 1
}

# Case 1: PrepareForSleep (true,) must trigger the pre-suspend lock
# and the secure watcher.
cat >"$STUB/out-true.txt" <<'EOF'
/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)
EOF
run_case "$STUB/out-true.txt"
if [ -s "$LOCK_LOG" ] && [ -s "$WAIT_LOG" ]; then
  echo "PASS: PrepareForSleep (true,) triggers lock and watcher"
else
  echo "FAIL: PrepareForSleep (true,) lock=$(wc -l <"$LOCK_LOG") watcher=$(wc -l <"$WAIT_LOG")"
  fail=1
fi

# Case 2: PrepareForSleep (false,) must trigger the resume backstop
# and must NOT trigger the pre-suspend lock or the watcher.
cat >"$STUB/out-false.txt" <<'EOF'
/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)
EOF
run_case "$STUB/out-false.txt"
if [ -s "$BACKSTOP_LOG" ] && [ ! -s "$LOCK_LOG" ] && [ ! -s "$WAIT_LOG" ]; then
  echo "PASS: PrepareForSleep (false,) triggers backstop only"
else
  echo "FAIL: PrepareForSleep (false,) backstop=$(wc -l <"$BACKSTOP_LOG") lock=$(wc -l <"$LOCK_LOG") watcher=$(wc -l <"$WAIT_LOG")"
  fail=1
fi

# Case 3: full cycle (true,) then (false,) triggers lock and backstop once each.
cat >"$STUB/out-cycle.txt" <<'EOF'
/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (true,)
/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep (false,)
EOF
run_case "$STUB/out-cycle.txt"
if [ "$(wc -l <"$LOCK_LOG")" -eq 1 ] && [ "$(wc -l <"$BACKSTOP_LOG")" -eq 1 ]; then
  echo "PASS: suspend/resume cycle triggers lock and backstop once each"
else
  echo "FAIL: cycle case lock=$(wc -l <"$LOCK_LOG") backstop=$(wc -l <"$BACKSTOP_LOG")"
  fail=1
fi

# Case 4: legacy two-line format, boolean true on the next line.
cat >"$STUB/out-two-true.txt" <<'EOF'
/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep
   boolean true
EOF
run_case "$STUB/out-two-true.txt"
if [ -s "$LOCK_LOG" ]; then
  echo "PASS: two-line (true) triggers lock via armed fallback"
else
  echo "FAIL: two-line (true) did not trigger lock"
  fail=1
fi

# Case 5: legacy two-line format, boolean false on the next line.
cat >"$STUB/out-two-false.txt" <<'EOF'
/org/freedesktop/login1: org.freedesktop.login1.Manager.PrepareForSleep
   boolean false
EOF
run_case "$STUB/out-two-false.txt"
if [ -s "$BACKSTOP_LOG" ] && [ ! -s "$LOCK_LOG" ]; then
  echo "PASS: two-line (false) triggers backstop via armed fallback"
else
  echo "FAIL: two-line (false) backstop=$(wc -l <"$BACKSTOP_LOG") lock=$(wc -l <"$LOCK_LOG")"
  fail=1
fi

exit "$fail"
