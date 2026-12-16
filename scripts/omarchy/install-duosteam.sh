#!/usr/bin/env bash
# install-duosteam.sh — Steam game runtime for the Retroid Pocket Duo Lite
#
# Post-stage2 step for the Omarchy image (run on the booted device, as the
# alarm user). Adapted from upstream duolinux's duosteam stack ( Waves 1-5,
# 2026-12, github testyfishy/duolinux duostack/apps/duosteam +
# overlay/usr/local/bin/duosteam-run ), reduced to the parts that run on
# Arch Linux ARM + Hyprland:
#
#   - Library downloads: DepotDownloader 3.4.0 native linux-arm64 build
#     (no Steam client needed on-device; login is handled by the tool).
#   - Windows games: Wine (ALARM) with Box64 for x86_64 executables,
#     upstream duosteam-run env defaults (TU_DEBUG=noconform, DXVK config,
#     A73 core pinning 4-7, per-game prefix under
#     ~/.local/share/duosteam/prefixes/<appid>).
#   - DXVK 2.7.1 dlls (upstream pinned version) staged into each prefix.
#   - gbe_fork (Goldberg) steam_api shims staged next to the game exe
#     (upstream "shim" steam mode; offline, no Steam client).
#
# NOT incorporated (upstream Debian/KDE-specific cross-build stack):
# the Qt duosteam launcher app, custom Mesa 26.3.x Turnip patches, FEX-2612
# and DXVK ARM64EC builds, Hangover Wine. Stock ALARM wine/mesa are used
# until those can be built and verified on stage2 hardware.
#
# Usage: install-duosteam.sh [--dry-run]
# Downloads are unchecksummed upstream release artifacts; versions are
# pinned below. Device verification is pending (first run on a stage2
# image): see docs/image-build-todo.md.
set -euo pipefail

DRY_RUN=0
[[ "${1:-}" == "--dry-run" ]] && DRY_RUN=1

DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
RUNTIME_DIR="$DATA_HOME/duosteam/runtime"
PREFIX_ROOT="$DATA_HOME/duosteam/prefixes"
BIN_DIR="$HOME/.local/bin"

DEPOT_VERSION="DepotDownloader_3.4.0"
DXVK_VERSION="2.7.1"
GBE_ASSET="emu-win-release-vs22.7z"

DEPOT_URL="https://github.com/SteamRE/DepotDownloader/releases/download/${DEPOT_VERSION}/DepotDownloader-linux-arm64.zip"
DXVK_URL="https://github.com/doitsujin/dxvk/releases/download/v${DXVK_VERSION}/dxvk-${DXVK_VERSION}.tar.gz"
GBE_API="https://api.github.com/repos/Detanup01/gbe_fork/releases/latest"

# NB (verified on device 2026-12-17): ALARM aarch64 has no wine/wine-staging/
# hangover package — wine is skipped by the availability guard below and the
# generated launcher needs a wine binary from elsewhere (custom Hangover
# build); DepotDownloader downloads work regardless. 7zip supersedes p7zip.
PACKAGES=(box64 wine mono 7zip p7zip unzip mangohud gamemode)

say() { printf '%s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }

plan() {
    say "[dry-run] would run: $*"
}
run() {
    if [[ $DRY_RUN -eq 1 ]]; then
        plan "$*"
    else
        say "+ $*"
        "$@"
    fi
}

say "duosteam installer (Omarchy post-stage2 step)"
say "  runtime dir:  $RUNTIME_DIR"
say "  prefix root:  $PREFIX_ROOT (.local/share/duosteam/prefixes/<appid>)"
say "  launcher env: TU_DEBUG=noconform DXVK_CONFIG=dxvk.maxChunkSize=32 (upstream duosteam-run defaults)"
say "  packages (ALARM, skipped when unavailable): ${PACKAGES[*]}"

if [[ $DRY_RUN -eq 1 ]]; then
    plan "sudo pacman --disable-sandbox -Sy --needed ${PACKAGES[*]}"
    plan "curl -L $DEPOT_URL -> unzip to $RUNTIME_DIR/depotdownloader"
    plan "curl -L $DXVK_URL -> extract x32/x64 dlls to $RUNTIME_DIR/dxvk"
    plan "curl latest $GBE_ASSET from Detanup01/gbe_fork -> extract to $RUNTIME_DIR/gbe_fork"
    plan "write launcher $BIN_DIR/duosteam-run (chmod +x)"
    say "[dry-run] no changes made"
    exit 0
fi

# --- packages (guarded: ALARM availability varies) ---------------------------
pkgs=()
for p in "${PACKAGES[@]}"; do
    if pacman -Si "$p" >/dev/null 2>&1; then
        pkgs+=("$p")
    else
        warn "$p not in ALARM repos, skipping"
    fi
done
if [[ ${#pkgs[@]} -gt 0 ]]; then
    sudo pacman --disable-sandbox -Sy --needed --noconfirm "${pkgs[@]}"
fi

mkdir -p "$RUNTIME_DIR/depotdownloader" "$RUNTIME_DIR/dxvk" "$BIN_DIR"

# --- DepotDownloader 3.4.0 (native linux-arm64) -------------------------------
say "DepotDownloader ${DEPOT_VERSION} (linux-arm64)..."
curl -fL "$DEPOT_URL" -o "$RUNTIME_DIR/depotdownloader.zip"
unzip -qo "$RUNTIME_DIR/depotdownloader.zip" -d "$RUNTIME_DIR/depotdownloader"
chmod +x "$RUNTIME_DIR/depotdownloader/DepotDownloader" 2>/dev/null || true

# --- DXVK dlls -----------------------------------------------------------------
say "DXVK ${DXVK_VERSION}..."
curl -fL "$DXVK_URL" -o "$RUNTIME_DIR/dxvk.tar.gz"
tar -xzf "$RUNTIME_DIR/dxvk.tar.gz" -C "$RUNTIME_DIR/dxvk" --strip-components=1

# --- gbe_fork steam_api shims (best effort) ------------------------------------
say "gbe_fork shims (latest ${GBE_ASSET})..."
gbe_url="$(curl -fsSL "$GBE_API" 2>/dev/null | grep -o "\"browser_download_url\": \"[^\"]*${GBE_ASSET}\"" | head -n 1 | cut -d'"' -f4 || true)"
if [[ -n "$gbe_url" ]]; then
    curl -fL "$gbe_url" -o "$RUNTIME_DIR/gbe_fork.7z"
    mkdir -p "$RUNTIME_DIR/gbe_fork"
    7z x -y -o"$RUNTIME_DIR/gbe_fork" "$RUNTIME_DIR/gbe_fork.7z" >/dev/null
else
    warn "could not resolve ${GBE_ASSET} latest release URL; shim step skipped"
fi

# --- launcher -------------------------------------------------------------------
say "writing launcher $BIN_DIR/duosteam-run"
cat > "$BIN_DIR/duosteam-run" <<'LAUNCHER'
#!/usr/bin/env bash
# duosteam-run — lean Steam game launcher for the Duo Lite (Omarchy).
# Generated by install-duosteam.sh; upstream duolinux duosteam-run env
# defaults, reduced for Arch Wine/Box64.
# usage: duosteam-run --exe PATH [--appid N] [--prefix DIR] [-- game-args...]
set -uo pipefail

EXE=""
APPID="0"
PREFIX=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --exe) EXE="${2:-}"; shift 2 ;;
        --appid) APPID="${2:-0}"; shift 2 ;;
        --prefix) PREFIX="${2:-}"; shift 2 ;;
        --) shift; break ;;
        *) echo "duosteam-run: unknown argument: $1" >&2; exit 2 ;;
    esac
done
if [[ -z "$EXE" || ! -f "$EXE" ]]; then
    echo "usage: duosteam-run --exe PATH [--appid N] [--prefix DIR] [-- args...]" >&2
    exit 2
fi

DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
RUNTIME_DIR="$DATA_HOME/duosteam/runtime"
PREFIX="${PREFIX:-$DATA_HOME/duosteam/prefixes/$APPID}"
export WINEPREFIX="$PREFIX"
export WINEARCH="${WINEARCH:-win64}"
export TU_DEBUG="${TU_DEBUG:-noconform}"
export DXVK_CONFIG="${DXVK_CONFIG:-dxvk.maxChunkSize=32}"

mkdir -p "$PREFIX"
if [[ ! -d "$PREFIX/system32" ]]; then
    wineboot --init >/dev/null 2>&1 || true
fi

# DXVK dlls into the prefix (upstream pinned 2.7.1), when staged
for dll in "$RUNTIME_DIR/dxvk/x64/"*.dll; do
    [[ -e "$dll" ]] && cp -n "$dll" "$PREFIX/system32/" 2>/dev/null || true
done
for dll in "$RUNTIME_DIR/dxvk/x32/"*.dll; do
    [[ -e "$dll" ]] && cp -n "$dll" "$PREFIX/system32/" 2>/dev/null || true
done

# gbe_fork steam_api shims next to the exe (upstream shim mode), when staged
if [[ -d "$RUNTIME_DIR/gbe_fork" ]]; then
    exe_dir="$(dirname -- "$EXE")"
    while IFS= read -r -d '' shim; do
        base="$(basename -- "$shim")"
        [[ -e "$exe_dir/$base" ]] || cp -n "$shim" "$exe_dir/$base" 2>/dev/null || true
    done < <(find "$RUNTIME_DIR/gbe_fork" -name 'steam_api*.dll' -print0 2>/dev/null)
fi

# Pin to the A73 cluster (cores 4-7) like upstream duosteam-run --a73-pin
PIN=()
if command -v taskset >/dev/null 2>&1; then
    PIN=(taskset -c 4-7)
fi

cd "$(dirname -- "$EXE")"
exec "${PIN[@]}" wine "$EXE" "$@"
LAUNCHER
chmod +x "$BIN_DIR/duosteam-run"

say ""
say "done. next steps:"
say "  1. download a game:   $RUNTIME_DIR/depotdownloader/DepotDownloader -username <steam-user> -app <appid>"
say "  2. run it:            duosteam-run --exe <path/to/game.exe> --appid <appid>"
say "     prefixes live in:  $PREFIX_ROOT/<appid>"
say "  3. fullscreen the game window on DSI-1 (duodeck stays on DP-1)."
say "note: custom upstream Mesa/FEX/DXVK-ARM64EC builds are not incorporated"
say "      yet; stock ALARM wine/mesa are used (see docs/image-build-todo.md)."
