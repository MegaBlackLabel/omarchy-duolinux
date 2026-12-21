#!/usr/bin/env bash
# Run on the Duo Lite (Stage B booted) as root: first with --dry-run. Run history: 2026-12-16/17 test installs (see docs/implementation-plan.md).
# Known gap: the platform-fix pacman hook runs PostTransaction, so omarchy package scriptlets in the SAME
# transaction still see the unpatched detector. If pacman output mentions aarch64-qualcomm, stop.
set -euo pipefail

LOG=/var/log/omarchy-stage2-duolite.log
mkdir -p /var/log
exec > >(tee -a "$LOG") 2>&1

die() { echo "ERROR: $*" >&2; exit 1; }

TARGET_USER=""
DRY_RUN=0
while [ $# -gt 0 ]; do
  case "$1" in
    --user) TARGET_USER="${2:-}"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) echo "Usage: $0 --user NAME [--dry-run]"; exit 0 ;;
    *) die "unknown arg: $1" ;;
  esac
done
[ -n "$TARGET_USER" ] || { echo "Usage: $0 --user NAME [--dry-run]" >&2; exit 1; }

run() {
  if [ "$DRY_RUN" = "1" ]; then
    printf '[dry-run] '; printf '%q ' "$@"; echo
  else
    printf '+ '; printf '%q ' "$@"; echo
    "$@"
  fi
}

# ---------------------------------------------------------------------------
# 1. Preflight
# ---------------------------------------------------------------------------
echo "== Preflight =="
[ "$EUID" -eq 0 ] || die "must run as root"
id -u "$TARGET_USER" >/dev/null 2>&1 || die "user '$TARGET_USER' does not exist"
[ "$(id -u "$TARGET_USER")" -ne 0 ] || die "user '$TARGET_USER' must be non-root"
[ "$(uname -m)" = "aarch64" ] || die "must be aarch64, got $(uname -m)"
[ -r /sys/firmware/devicetree/base/model ] || die "no device tree model"
DT_MODEL="$(tr -d '\0' < /sys/firmware/devicetree/base/model)"
[[ "$DT_MODEL" == *"Duo Lite"* ]] || die "device model '$DT_MODEL' is not Duo Lite"
KREL="$(uname -r)"
[[ "$KREL" == *nf* ]] || die "kernel must be a duolinux nf kernel, got $KREL"
ROOT_SRC="$(findmnt -no SOURCE /)"
LABEL="$(blkid -s LABEL -o value "$ROOT_SRC" 2>/dev/null || true)"
[ "$LABEL" = "STORAGE" ] || die "root fs label must be STORAGE, got '$LABEL'"
AVAIL="$(df --output=avail -B1 / | tail -1 | tr -d ' ')"
MIN=$((6*1024*1024*1024))
[ "$AVAIL" -ge "$MIN" ] || die "need >= 6 GiB free on /, have $AVAIL bytes"
curl -fsSI https://pkgs.omarchy.org/stable/aarch64/omarchy.db >/dev/null \
  || die "cannot reach https://pkgs.omarchy.org/stable/aarch64/omarchy.db"
echo "OK: model='$DT_MODEL' kernel=$KREL label=$LABEL free=$AVAIL"

# ---------------------------------------------------------------------------
# 2. Pacman safety: IgnorePkg
# ---------------------------------------------------------------------------
echo "== Pacman IgnorePkg =="
IGNORE_LINE='IgnorePkg = linux-aarch64 linux-aarch64-headers linux-omarchy linux-omarchy-headers limine limine-mkinitcpio-hook limine-snapper-sync omarchy-boot-secure systemd-boot-omarchy-signed omarchy-boot-systemd linux-aarch64-pkgbase-shim alsa-ucm-conf'

if grep -qxF -- "$IGNORE_LINE" /etc/pacman.conf; then
  echo "IgnorePkg already set"
elif [ "$DRY_RUN" = "1" ]; then
  echo "[dry-run] would set IgnorePkg in /etc/pacman.conf"
else
  [ -f /etc/pacman.conf.pre-omarchy ] || cp -a /etc/pacman.conf /etc/pacman.conf.pre-omarchy
  python3 - <<PY
IGNORE = """$IGNORE_LINE"""
path = "/etc/pacman.conf"
with open(path) as f: lines = f.readlines()
opt = next((i for i,l in enumerate(lines) if l.rstrip('\n').strip() == '[options]'), None)
if opt is None: raise SystemExit("[options] section not found")
end = len(lines)
for i in range(opt+1, len(lines)):
    s = lines[i].rstrip('\n').strip()
    if s.startswith('[') and s.endswith(']'):
        end = i; break
for i in range(opt+1, end):
    if lines[i].lstrip().startswith('IgnorePkg'):
        lines[i] = IGNORE + '\n'
        break
else:
    lines.insert(opt+1, IGNORE + '\n')
with open(path, 'w') as f: f.writelines(lines)
PY
  echo "IgnorePkg set"
fi

# Fewer parallel downloads: the USB-gadget/WiFi path resets under load.
if grep -q '^ParallelDownloads' /etc/pacman.conf; then
  if [ "$DRY_RUN" = "1" ]; then
    echo "[dry-run] would set ParallelDownloads=2 in /etc/pacman.conf"
  else
    sed -i 's/^ParallelDownloads = .*/ParallelDownloads = 2/' /etc/pacman.conf
    echo "ParallelDownloads=2 set"
  fi
fi

# ---------------------------------------------------------------------------
# 3. Omarchy signing key
# ---------------------------------------------------------------------------
echo "== Omarchy signing key =="
TMPGNUPG="$(mktemp -d)"
KEYFILE="$(mktemp)"
cleanup() {
  if [ -n "${TMPGNUPG:-}" ] && [ -d "$TMPGNUPG" ]; then
    gpgconf --homedir "$TMPGNUPG" --kill all 2>/dev/null || true
    rm -rf "$TMPGNUPG"
  fi
  [ -n "${KEYFILE:-}" ] && [ -f "$KEYFILE" ] && rm -f "$KEYFILE"
}
trap cleanup EXIT

if [ "$DRY_RUN" = "1" ]; then
  echo "[dry-run] would import omarchy signing key 40DFB630FF42BCFFB047046CF0134EE680CAC571"
else
  export GNUPGHOME="$TMPGNUPG"
  gpg --batch --quiet --auto-key-locate clear,nodefault,wkd --locate-external-keys pkgs@omarchy.org
  gpg --batch --export 40DFB630FF42BCFFB047046CF0134EE680CAC571 > "$KEYFILE"
  [ -s "$KEYFILE" ] || die "exported omarchy key is empty"
  unset GNUPGHOME
  pacman-key --init
  pacman-key --populate archlinuxarm
  pacman-key --add "$KEYFILE"
  pacman-key --lsign-key 40DFB630FF42BCFFB047046CF0134EE680CAC571
  echo "Omarchy signing key imported and locally signed"
fi

# ---------------------------------------------------------------------------
# 4. Omarchy repo + keyring
# ---------------------------------------------------------------------------
echo "== Omarchy repo =="
if grep -q '^\[omarchy\]' /etc/pacman.conf; then
  echo "[omarchy] repo already present"
elif [ "$DRY_RUN" = "1" ]; then
  echo "[dry-run] would insert [omarchy] repo block into /etc/pacman.conf"
else
  [ -f /etc/pacman.conf.pre-omarchy ] || cp -a /etc/pacman.conf /etc/pacman.conf.pre-omarchy
  python3 - <<'PY'
path = "/etc/pacman.conf"
with open(path) as f: lines = f.readlines()
block = "[omarchy]\nSigLevel = Required DatabaseOptional\nServer = https://pkgs.omarchy.org/stable/$arch\n\n"
out, done = [], False
for l in lines:
    if not done and l.rstrip('\n').strip() == '[core]':
        out.append(block); done = True
    out.append(l)
if not done:
    out.append('\n' + block)
with open(path, 'w') as f: f.writelines(out)
PY
  echo "[omarchy] repo block added"
fi

run pacman --disable-sandbox -Sy --noconfirm omarchy-keyring
run pacman --disable-sandbox -Su --noconfirm

# ---------------------------------------------------------------------------
# 5. Platform guard: fix script + pacman hook
# ---------------------------------------------------------------------------
echo "== Installing duolite platform fix =="
if [ "$DRY_RUN" = "1" ]; then
  echo "[dry-run] would write /usr/local/sbin/duolite-omarchy-platform-fix"
  echo "[dry-run] would write /etc/pacman.d/hooks/90-duolite-omarchy-platform.hook"
else
  mkdir -p /usr/local/sbin /etc/pacman.d/hooks
  cat > /usr/local/sbin/duolite-omarchy-platform-fix <<'FIXEOF'
#!/usr/bin/env bash
set -euo pipefail
OLD='    elif [[ -z $sys || -d $sys/firmware/efi ]]; then'
NEW='    elif false; then  # duolite: OpenABL exposes EFI but this is not a Snapdragon laptop'
paths=()
while IFS= read -r p; do paths+=("$p"); done < <(pacman -Qlq omarchy 2>/dev/null | grep '/omarchy-hw-platform$' || true)
for d in /usr/share/omarchy/bin /usr/bin; do
  [ -f "$d/omarchy-hw-platform" ] && paths+=("$d/omarchy-hw-platform")
done
if [ ${#paths[@]} -eq 0 ]; then
  echo "duolite-fix: omarchy-hw-platform not found" >&2
  exit 0
fi
mapfile -t paths < <(printf '%s\n' "${paths[@]}" | sort -u)
for f in "${paths[@]}"; do
  if grep -qF -- "$NEW" "$f" 2>/dev/null; then
    echo "duolite-fix: already patched: $f"; continue
  fi
  if ! grep -qF -- "$OLD" "$f" 2>/dev/null; then
    echo "duolite-fix: WARN: target line not found in $f" >&2; continue
  fi
  python3 - "$f" "$OLD" "$NEW" <<'PY'
import sys
f, o, n = sys.argv[1], sys.argv[2], sys.argv[3]
with open(f) as fh: lines = fh.readlines()
out, patched = [], False
for line in lines:
    if not patched and line.rstrip('\n') == o:
        out.append(n + '\n'); patched = True
    else:
        out.append(line)
if not patched: sys.exit("line not found")
with open(f, 'w') as fh: fh.writelines(out)
PY
  echo "duolite-fix: patched: $f"
done
FIXEOF
  chmod 755 /usr/local/sbin/duolite-omarchy-platform-fix
  cat > /etc/pacman.d/hooks/90-duolite-omarchy-platform.hook <<'HOOKEOF'
[Trigger]
Operation = Install
Operation = Upgrade
Type = Package
Target = omarchy

[Action]
Description = Duo Lite: keep omarchy-hw-platform at aarch64
When = PostTransaction
Exec = /usr/local/sbin/duolite-omarchy-platform-fix
HOOKEOF
  echo "platform fix + hook installed"
fi

# ---------------------------------------------------------------------------
# 6. Install omarchy + extras
# ---------------------------------------------------------------------------
echo "== Installing omarchy =="
# libhyprgraphics.so=6 for the omarchy-repo Hyprland: ALARM extra now
# ships hyprgraphics 0.8.0 (so=7) while omarchy hyprland needs so=6, and
# extra hyprland dies on duodeck layer restacks. Build hyprgraphics
# 0.7.0 from source and package it as a hyprgraphics provider first.
if pacman -Q libhyprgraphics-so6 >/dev/null 2>&1; then
  echo "libhyprgraphics-so6 already installed"
elif [ "$DRY_RUN" = "1" ]; then
  echo "[dry-run] would build and install libhyprgraphics-so6 (hyprgraphics 0.7.0)"
else
  run pacman --disable-sandbox -S --needed --noconfirm base-devel cmake ninja hyprutils
  SO6_DIR="$(mktemp -d)"
  chown "$TARGET_USER" "$SO6_DIR"
  runuser -u "$TARGET_USER" -- sh -c "cd '$SO6_DIR' && curl -fsSL -o hg.tar.gz https://github.com/hyprwm/hyprgraphics/archive/refs/tags/v0.7.0.tar.gz && tar xf hg.tar.gz && cmake -S hyprgraphics-0.7.0 -B hyprgraphics-0.7.0/build -DCMAKE_INSTALL_PREFIX=/usr/local -DCMAKE_BUILD_TYPE=Release >/dev/null && cmake --build hyprgraphics-0.7.0/build -j4 >/dev/null && mkdir -p stage/usr/local/lib && cp hyprgraphics-0.7.0/build/libhyprgraphics.so.0.7.0 stage/usr/local/lib/ && ln -sf libhyprgraphics.so.0.7.0 stage/usr/local/lib/libhyprgraphics.so.6 && ln -sf libhyprgraphics.so.0.7.0 stage/usr/local/lib/libhyprgraphics.so"
  cat > "$SO6_DIR/PKGBUILD" <<'PKGBUILD_EOF'
pkgname=libhyprgraphics-so6
pkgver=0.7.0
pkgrel=1
pkgdesc="hyprgraphics 0.7.0 (soname 6) built from source for omarchy hyprland"
arch=(aarch64)
depends=(hyprutils)
provides=('libhyprgraphics.so=6-64' 'hyprgraphics')
# No conflicts/replaces: coexists with extra hyprgraphics (so.7 in /usr/lib,
# needed by hyprtoolkit). This package only adds the so.6 compat lib under
# /usr/local/lib, so no file overlap.
package() {
  install -Dm755 "$SO6_STAGE/libhyprgraphics.so.0.7.0" "$pkgdir/usr/local/lib/libhyprgraphics.so.0.7.0"
  ln -s libhyprgraphics.so.0.7.0 "$pkgdir/usr/local/lib/libhyprgraphics.so.6"
  ln -s libhyprgraphics.so.0.7.0 "$pkgdir/usr/local/lib/libhyprgraphics.so"
}
PKGBUILD_EOF
  chown "$TARGET_USER" "$SO6_DIR/PKGBUILD"
  runuser -u "$TARGET_USER" -- env SO6_STAGE="$SO6_DIR/stage/usr/local/lib" sh -c "cd '$SO6_DIR' && makepkg -f >/dev/null"
  run pacman --disable-sandbox -U --noconfirm "$SO6_DIR"/libhyprgraphics-so6-*.pkg.tar.*
  rm -rf "$SO6_DIR"
fi

# libdisplay-info.so=3 for the omarchy-repo Hyprland stack: ALARM extra now
# ships libdisplay-info 0.4.0 (so=4) while omarchy-repo aquamarine/wlroots
# need so=3. Build libdisplay-info 0.3.0 from source (Debian pool orig
# tarball; freedesktop GitLab archive/clone now require auth) and package
# it as a libdisplay-info.so.3 provider first. Coexists with the extra
# so.4 lib under /usr/local/lib (no file overlap), like libhyprgraphics-so6.
if pacman -Q libdisplay-info-so3 >/dev/null 2>&1; then
  echo "libdisplay-info-so3 already installed"
elif [ "$DRY_RUN" = "1" ]; then
  echo "[dry-run] would build and install libdisplay-info-so3 (libdisplay-info 0.3.0)"
else
  run pacman --disable-sandbox -S --needed --noconfirm meson
  LDI_DIR="$(mktemp -d)"
  chown "$TARGET_USER" "$LDI_DIR"
  runuser -u "$TARGET_USER" -- sh -c "cd '$LDI_DIR' && curl -fsSL -o ldi.tar.bz2 https://deb.debian.org/debian/pool/main/libd/libdisplay-info/libdisplay-info_0.3.0.orig.tar.bz2 && tar xf ldi.tar.bz2 && meson setup libdisplay-info-0.3.0/build libdisplay-info-0.3.0 >/dev/null && ninja -C libdisplay-info-0.3.0/build >/dev/null && mkdir -p stage/usr/local/lib && cp libdisplay-info-0.3.0/build/libdisplay-info.so.0.3.0 stage/usr/local/lib/ && ln -sf libdisplay-info.so.0.3.0 stage/usr/local/lib/libdisplay-info.so.3 && ln -sf libdisplay-info.so.0.3.0 stage/usr/local/lib/libdisplay-info.so"
  cat > "$LDI_DIR/PKGBUILD" <<'PKGBUILD_EOF'
pkgname=libdisplay-info-so3
pkgver=0.3.0
pkgrel=1
pkgdesc="libdisplay-info 0.3.0 (soname 3) built from source for omarchy hyprland"
arch=(aarch64)
provides=('libdisplay-info.so=3-64')
# No conflicts/replaces: coexists with extra libdisplay-info (so.4 in
# /usr/lib). This package only adds the so.3 compat lib under /usr/local/lib.
package() {
  install -Dm755 "$LDI_STAGE/libdisplay-info.so.0.3.0" "$pkgdir/usr/local/lib/libdisplay-info.so.0.3.0"
  ln -s libdisplay-info.so.0.3.0 "$pkgdir/usr/local/lib/libdisplay-info.so.3"
  ln -s libdisplay-info.so.0.3.0 "$pkgdir/usr/local/lib/libdisplay-info.so"
}
PKGBUILD_EOF
  chown "$TARGET_USER" "$LDI_DIR/PKGBUILD"
  runuser -u "$TARGET_USER" -- env LDI_STAGE="$LDI_DIR/stage/usr/local/lib" sh -c "cd '$LDI_DIR' && makepkg -f >/dev/null"
  run pacman --disable-sandbox -U --noconfirm "$LDI_DIR"/libdisplay-info-so3-*.pkg.tar.*
  rm -rf "$LDI_DIR"
fi

# Do NOT --ignore hyprgraphics here: hyprtoolkit (via hyprland-guiutils)
# needs libhyprgraphics.so=7 from extra, while omarchy hyprland needs so.6
# from libhyprgraphics-so6 above. They coexist (different dirs/sonames).
run pacman --disable-sandbox -S --needed --noconfirm omarchy

EXTRA_PKGS="hyprland uwsm xdg-desktop-portal-hyprland alacritty squeekboard"
AVAILABLE=()
for p in $EXTRA_PKGS; do
  if pacman -Si "$p" >/dev/null 2>&1; then
    AVAILABLE+=("$p")
  else
    echo "WARN: package not found, skipping: $p" >&2
  fi
done
if [ ${#AVAILABLE[@]} -gt 0 ]; then
  run pacman --disable-sandbox -S --needed --noconfirm "${AVAILABLE[@]}"
fi

# ---------------------------------------------------------------------------
# 7. Verify platform fix
# ---------------------------------------------------------------------------
echo "== Verify platform =="
if [ "$DRY_RUN" != "1" ]; then
  /usr/local/sbin/duolite-omarchy-platform-fix || true
  HW_BIN="$(command -v omarchy-hw-platform 2>/dev/null || true)"
  if [ -z "$HW_BIN" ]; then
    HW_BIN="$(pacman -Qlq omarchy 2>/dev/null | grep '/omarchy-hw-platform$' | head -1 || true)"
  fi
  [ -n "$HW_BIN" ] || die "omarchy-hw-platform not found after install"
  PLATFORM_OUT="$("$HW_BIN" 2>/dev/null || echo '__FAILED__')"
  if [ "$PLATFORM_OUT" != "aarch64" ]; then
    echo "!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"
    echo "!! platform check FAILED: omarchy-hw-platform printed '$PLATFORM_OUT'"
    echo "!! expected exactly: aarch64"
    echo "!! DO NOT run omarchy-apply-system or omarchy-update!"
    echo "!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"
    exit 1
  fi
  echo "Platform check OK: $PLATFORM_OUT ($HW_BIN)"
else
  PLATFORM_OUT="aarch64 (dry-run)"
  echo "[dry-run] would verify omarchy-hw-platform prints 'aarch64'"
fi

# ---------------------------------------------------------------------------
# 8. Forbidden packages
# ---------------------------------------------------------------------------
echo "== Forbidden packages =="
FORBIDDEN="linux-omarchy limine omarchy-boot-secure systemd-boot-omarchy-signed omarchy-boot-systemd"
for p in $FORBIDDEN; do
  if pacman -Q "$p" >/dev/null 2>&1; then
    echo "!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"
    echo "!! WARNING: forbidden package is installed: $p"
    echo "!! Please remove it manually (this script will not)."
    echo "!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"
  fi
done

# ---------------------------------------------------------------------------
# 9. omarchy-apply-system (optional)
# ---------------------------------------------------------------------------
APPLY_BIN="$(command -v omarchy-apply-system 2>/dev/null || true)"
if [ -z "$APPLY_BIN" ]; then
  APPLY_BIN="$(pacman -Qlq omarchy 2>/dev/null | grep '/omarchy-apply-system$' | head -1 || true)"
fi
if [ "${APPLY_SYSTEM:-0}" = "1" ]; then
  if [ -z "$APPLY_BIN" ]; then
    echo "WARN: omarchy-apply-system not found; skipping"
  else
    run "$APPLY_BIN" --install-user "$TARGET_USER" --first-install
  fi
else
  echo "Skipping omarchy-apply-system (APPLY_SYSTEM != 1)."
  echo "To apply system config manually as root, run:"
  echo "  ${APPLY_BIN:-omarchy-apply-system} --install-user $TARGET_USER --first-install"
  echo "or re-run this script with: APPLY_SYSTEM=1 $0 --user $TARGET_USER"
fi

# ---------------------------------------------------------------------------
# 9a. Lock screen PAM (omarchy-apply-lock)
# ---------------------------------------------------------------------------
# omarchy-apply-system installs /etc/pam.d/omarchy-lock-password, which the
# lock plugin requires before it will engage at all (lock() returns
# "missing-pam" without it). apply-system cannot run on the ext4 rootfs
# (its snapper step needs btrfs), so run the targeted helper directly.
# Idempotent; safe even when APPLY_SYSTEM=1 also runs it.
echo "== Lock screen PAM =="
LOCK_BIN="$(command -v omarchy-apply-lock 2>/dev/null || true)"
if [ -z "$LOCK_BIN" ]; then
  LOCK_BIN="$(pacman -Qlq omarchy 2>/dev/null | grep '/omarchy-apply-lock$' | head -1 || true)"
fi
if [ -z "$LOCK_BIN" ]; then
  echo "WARN: omarchy-apply-lock not found; lock screen PAM deferred"
else
  run env OMARCHY_INSTALL_USER="$TARGET_USER" "$LOCK_BIN"
fi

# 9b. Quiet boot finalize (Plymouth omarchy-duo theme)
# ---------------------------------------------------------------------------
# The omarchy-duo theme is derived from the stock Omarchy Plymouth theme,
# so it can only be created after Omarchy itself is installed (step 6).
# The hold service, masks and bottom-blank units ship in the Stage B image.
if [ -x /usr/local/share/duo-quiet-boot/install-omarchy-duo-theme.sh ]; then
  run /usr/local/share/duo-quiet-boot/install-omarchy-duo-theme.sh apply
else
  echo "WARN: omarchy-duo theme installer not found; quiet boot theme deferred"
fi

# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# 9c. Duo session finalize (Hyprland config, monitors, session autostart)
# ---------------------------------------------------------------------------
# omarchy-apply-system does not overwrite an existing ~/.config/hypr, and
# the image ships only Duo snippets there. Install the stock Omarchy
# config when Hyprland's autogenerated example is in the way, append the
# Duo snippets, and enable the uwsm session unit for the target user.
HYPR_DIR="/home/$TARGET_USER/.config/hypr"
if [ ! -f "$HYPR_DIR/hyprland.lua" ] || grep -q "autogenerated = true" "$HYPR_DIR/hyprland.lua" 2>/dev/null; then
  run runuser -u "$TARGET_USER" -- cp /usr/share/omarchy/config/hypr/hyprland.lua /usr/share/omarchy/config/hypr/autostart.lua /usr/share/omarchy/config/hypr/bindings.lua /usr/share/omarchy/config/hypr/looknfeel.lua /usr/share/omarchy/config/hypr/monitors.lua "$HYPR_DIR/"
fi
grep -q "duo-dsi1-menus" "$HYPR_DIR/hyprland.lua" 2>/dev/null || run runuser -u "$TARGET_USER" -- sh -c "cat '$HYPR_DIR/hyprland.lua.snippet' >> '$HYPR_DIR/hyprland.lua'"
grep -q "duo-duodeck" "$HYPR_DIR/autostart.lua" 2>/dev/null || run runuser -u "$TARGET_USER" -- sh -c "cat '$HYPR_DIR/autostart.lua.snippet' >> '$HYPR_DIR/autostart.lua'"
grep -q "Duo Lite: top panel" "$HYPR_DIR/monitors.lua" 2>/dev/null || run runuser -u "$TARGET_USER" -- sh -c "cat '$HYPR_DIR/monitors.lua.snippet' >> '$HYPR_DIR/monitors.lua'"
run runuser -u "$TARGET_USER" -- mkdir -p "/home/$TARGET_USER/.config/systemd/user/wayland-wm@hyprland.desktop.service.d" "/home/$TARGET_USER/.config/systemd/user/default.target.wants"
run runuser -u "$TARGET_USER" -- sh -c "printf '[Service]\nTimeoutStartSec=180\n' > '/home/$TARGET_USER/.config/systemd/user/wayland-wm@hyprland.desktop.service.d/timeout.conf'"
run runuser -u "$TARGET_USER" -- ln -sfn /usr/lib/systemd/user/wayland-wm@hyprland.desktop.service "/home/$TARGET_USER/.config/systemd/user/default.target.wants/wayland-wm@hyprland.desktop.service"

# 10. Summary
# ---------------------------------------------------------------------------
echo
echo "================= SUMMARY ================="
pacman -Q omarchy hyprland 2>/dev/null || true
echo "platform: ${PLATFORM_OUT:-unknown}"
echo
echo "Next steps:"
echo "  1. Log in on tty1 as '$TARGET_USER'"
echo "  2. Start Hyprland: uwsm start hyprland.desktop"
echo "  3. Try in Hyprland monitor config:"
echo "       monitor = DSI-1, preferred, 0x0, 1.6, transform, 3"
echo "       monitor = DP-1, preferred, 0x675, 1.6"
echo "Log: $LOG"
echo "==========================================="
