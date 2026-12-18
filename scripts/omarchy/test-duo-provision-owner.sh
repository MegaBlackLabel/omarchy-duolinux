#!/usr/bin/env bash
# Tests for duo-provision-owner (provisioning Phase 3 root helper):
# validates inputs, creates the owner (stubbed useradd/chpasswd/runuser),
# renders the user overlay into the new home with /home/alarm refs
# substituted, switches autologin, writes the owner record. No root
# needed: everything runs against temp fixtures via env overrides.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
HELPER="$SCRIPT_DIR/../../image-build/overlay/usr/local/bin/duo-provision-owner"
fail=0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# fixtures: stub binaries recording their argv
stubdir="$tmp/stubbin"
mkdir -p "$stubdir"
cat > "$stubdir/useradd" <<'EOF'
#!/bin/sh
echo "useradd $*" >> "$STUB_LOG"
# parse -d home dir if given, else last arg is the username
user=""
for a in "$@"; do user="$a"; done
mkdir -p "$DUO_HOME_ROOT/$user"
chmod 2775 "$DUO_HOME_ROOT/$user"
EOF
cat > "$stubdir/chpasswd" <<'EOF'
#!/bin/sh
echo "chpasswd $*" >> "$STUB_LOG"
cat > /dev/null
EOF
cat > "$stubdir/runuser" <<'EOF'
#!/bin/sh
echo "runuser $*" >> "$STUB_LOG"
exit 0
EOF
chmod +x "$stubdir"/useradd "$stubdir"/chpasswd "$stubdir"/runuser

# fixtures: overlay source with /home/alarm references
ovsrc="$tmp/overlay-src"
mkdir -p "$ovsrc/.config/hypr" "$ovsrc/.local/bin"
printf 'exec /home/alarm/.local/bin/duo-duodeck.sh\n' > "$ovsrc/.config/hypr/autostart.lua"
printf '#!/bin/sh\necho /home/alarm/data\n' > "$ovsrc/.local/bin/duo-test"
chmod +x "$ovsrc/.local/bin/duo-test"
for pair in "hyprland.lua:duo-dsi1-menus" "autostart.lua:duo_pending" "monitors.lua:Duo Lite: top panel"; do
    name="${pair%%:*}"; marker="${pair#*:}"
    printf -- '-- stock %s\n' "$name" > "$ovsrc/.config/hypr/$name"
    printf -- '-- snippet %s\n' "$marker\n" > "$ovsrc/.config/hypr/$name.snippet"
done

# fixtures: autologin template (mirror of the shipped file's shape)
printf '[Service]\nExecStart=\nExecStart=-/sbin/agetty -o "-p -f -- \\\\u" --noclear --autologin alarm %%I $TERM\n' > "$tmp/autologin.conf"

export STUB_LOG="$tmp/stub.log"
export DUO_PROVISION_STATE="$tmp/state"
export DUO_OVERLAY_SRC="$ovsrc"
export DUO_HOME_ROOT="$tmp/home"
export DUO_AUTOLOGIN_CONF="$tmp/autologin.conf"
export DUO_HOSTNAME_FILE="$tmp/hostname"
export DUO_HOSTS_FILE="$tmp/hosts"
printf '127.0.0.1 localhost\n127.0.1.1 alarm\n' > "$DUO_HOSTS_FILE"
export DUO_LOCALTIME_LINK="$tmp/localtime"
export DUO_USERADD_BIN="$stubdir/useradd"
export DUO_CHPASSWD_BIN="$stubdir/chpasswd"
export DUO_RUNUSER_BIN="$stubdir/runuser"
export DUO_RENDER_NO_CHOWN=1
printf 'ssh-ed25519 AAAAtestkey alarm@host\n' > "$tmp/alarm-authkeys"
export DUO_ALARM_AUTHKEYS="$tmp/alarm-authkeys"
printf 'fake-duodeck-binary\n' > "$tmp/duodeck-bin"
export DUO_ALARM_DUODECK_BIN="$tmp/duodeck-bin"
mkdir -p "$DUO_PROVISION_STATE" "$DUO_HOME_ROOT"
: > "$STUB_LOG"

check() { # name expected actual
    if [[ "$2" == "$3" ]]; then
        echo "ok - $1"
    else
        echo "FAIL - $1: expected [$2] got [$3]"
        fail=1
    fi
}

# 1. invalid usernames are refused before any account tool runs
for bad in "Bad Name" "../x" "alarm" "root" ""; do
    printf 'secretpw\n' | bash "$HELPER" "$bad" host1 UTC >/dev/null 2>&1
    rc=$?
    check "invalid username [$bad] refused" "1" "$rc"
done
check "no useradd calls yet" "" "$(grep useradd "$STUB_LOG" || true)"

# 2. bad timezone is refused before useradd
printf 'secretpw\n' | bash "$HELPER" ownerx host1 No/SuchZone >/dev/null 2>&1
check "bad timezone refused" "1" "$?"
check "still no useradd calls" "" "$(grep useradd "$STUB_LOG" || true)"

# 3. happy path: useradd, chpasswd, render, autologin, owner record, pending gone
touch "$DUO_PROVISION_STATE/pending"
printf 'secretpw\n' | bash "$HELPER" ownerx myhost Europe/London >/dev/null 2>&1
check "happy path exits 0" "0" "$?"
check "useradd called with groups" "useradd -m -G wheel,video,audio,input" "$(grep '^useradd' "$STUB_LOG" | sed 's/ -s .*//')"
check "chpasswd called" "1" "$(grep -c '^chpasswd' "$STUB_LOG")"
check "render substituted autostart.lua" "exec /home/ownerx/.local/bin/duo-duodeck.sh" "$(cat "$DUO_HOME_ROOT/ownerx/.config/hypr/autostart.lua")"
check "render substituted script" "#!/bin/sh" "$(head -n1 "$DUO_HOME_ROOT/ownerx/.local/bin/duo-test")"
check "no /home/alarm refs left" "0" "$(grep -rl '/home/alarm' "$DUO_HOME_ROOT/ownerx" 2>/dev/null | wc -l)"
check "autologin switched" "1" "$(grep -c -- '--autologin ownerx' "$DUO_AUTOLOGIN_CONF")"
check "hostname written" "myhost" "$(cat "$DUO_HOSTNAME_FILE")"
check "hosts 127.0.1.1 updated" "127.0.1.1	myhost" "$(grep '^127\.0\.1\.1' "$DUO_HOSTS_FILE")"
check "owner record written" "ownerx" "$(awk '{print $1}' "$DUO_PROVISION_STATE/owner")"
check "pending removed" "absent" "$(test -e "$DUO_PROVISION_STATE/pending" && echo present || echo absent)"
check "provision-user invoked via runuser" "1" "$(grep -c 'omarchy-provision-user' "$STUB_LOG")"
check "authorized_keys carried over" "ssh-ed25519 AAAAtestkey alarm@host" "$(cat "$DUO_HOME_ROOT/ownerx/.ssh/authorized_keys")"
check "authorized_keys mode 600" "600" "$(stat -c %a "$DUO_HOME_ROOT/ownerx/.ssh/authorized_keys")"
check "duodeck binary carried over" "fake-duodeck-binary" "$(cat "$DUO_HOME_ROOT/ownerx/.local/bin/duodeck")"
check "duodeck binary mode 755" "755" "$(stat -c %a "$DUO_HOME_ROOT/ownerx/.local/bin/duodeck")"
check "hyprland snippet appended" "1" "$(grep -c duo-dsi1-menus "$DUO_HOME_ROOT/ownerx/.config/hypr/hyprland.lua")"
check "autostart snippet appended" "1" "$(grep -c duo_pending "$DUO_HOME_ROOT/ownerx/.config/hypr/autostart.lua")"
check "monitors snippet appended" "1" "$(grep -c 'Duo Lite: top panel' "$DUO_HOME_ROOT/ownerx/.config/hypr/monitors.lua")"
check "home mode normalized to 755" "755" "$(stat -c %a "$DUO_HOME_ROOT/ownerx")"

# 4. already provisioned -> refuse without --force
printf 'secretpw\n' | bash "$HELPER" othery host2 UTC >/dev/null 2>&1
check "second owner refused" "1" "$?"

exit "$fail"
