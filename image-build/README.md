# Image build (box-only sources, imported 2026-12-06)

These files were copied from the build workspace `/workspace/duolite-sd/`
so other agents can continue the SD image work. They are **not** a turnkey
rebuild of the current live Duo: the live system has later fixes listed in
`docs/image-build-todo.md` and `docs/implementation-plan.md` that still need
to be folded in.

The user-side live overlay lives in this repo at `overlay/alarm/` (Hyprland,
duodeck units, pro-audio). This directory's `overlay/` is the **system**
overlay used when building the Stage B ALARM image (`etc/`, `/usr/local/bin`,
USB-gadget sshd, firstboot, diag, modem helpers).

## Layout

| path | what |
| --- | --- |
| `scripts/build-alarm-duolite.sh` | Builds the Stage B ALARM + duolinux-kernel SD image (loop devices only). |
| `scripts/omarchy-stage2-duolite.sh` | Installs Omarchy on a booted Stage B system. Header still says reviewed 2026-12-04 and **not run yet** as of that date. The live Duo already has Omarchy plus later fixes; do not re-run blindly. Prefer folding the live state into the next image. |
| `PLAN.md` | Historical plan (2026-12-04 JST) for the Stage B image. Some details (Hyprland version, OSK) are stale; see `docs/implementation-plan.md`. |
| `MORNING_ja.md` | Japanese SD-write / OpenABL boot checklist (2026-12-04). Default and live passwords were redacted. |
| `specs/` | The write-up prompts that produced the scripts (`SPEC-*.md`). |
| `overlay/` | System overlay consumed by `build-alarm-duolite.sh`. |

Quiet-fan DTB sources and artifacts are in `scripts/quiet-fan/` (next to
`scripts/quiet-boot/`). As of 2026-12-06 11:26 JST Asia/Tokyo, the live Duo
`/boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb` sha256 is
`3180ef29f6ef2e66d60b77b75d774d6f91825e894484842e4d26503e1d8cb0a0` (the quiet
artifact). Stock is kept on the device as
`/boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.stock`
(`c3c1635a15f6ee05985236d9d7af83028ca9edf556cffcfd1882e80b93667cc9`).
`scripts/quiet-fan/APPLY-AND-RECOVERY.md` was written earlier as "PREPARED
ONLY" and may be stale on that point; still get explicit owner approval
before writing `/boot`.

## Path guard

`build-alarm-duolite.sh` defaults and `guard_path` / `safe_losetup` only allow
paths under `/workspace/duolite-sd/`. Environment variables (`WORK`,
`ALARM_TGZ`, `DUO_IMG`, `OVERLAY`, `OUT_IMG`) can change inputs, but the
safety guard will still reject anything outside that directory. Update the
guard deliberately before running a build from this repository.

## Large artifacts (not in git)

Do not commit images, tarballs, or firmware dumps. On the box they remain at:

| file | sha256 | approx. size | box path |
| --- | --- | --- | --- |
| Stage B `alarm-duolite-sd.img.xz` | `e18ba6d7657bf679a17f63c87792950d92622b8cb5da619570b69b44cfd670ad` | ~0.92 GiB | `/workspace/duolite-sd/work/alarm-duolite-sd.img.xz` |
| Stage B `alarm-duolite-sd.img` | `ea8e0a28d4a64982d5c9332051d826173baa44f2e9ca456eb25c9707c037d766` | 8 GiB | `/workspace/duolite-sd/work/alarm-duolite-sd.img` |
| Stage B `alarm-duolite-sd.img.bmap` | `12680db2dd7174c2378ff0c319969842d094b0ddba346ba713d6fb2b7abf5ffc` | | `/workspace/duolite-sd/work/alarm-duolite-sd.img.bmap` |
| duolinux v0.1.0 `duolinux-v0.1.0-duol-sd.img.xz` | `d0690bee752e700c66b02e61bca0ce63e0948fa7c9a146de680dd8c682cb628f` | ~2.6 GiB | `/workspace/duolite-sd/downloads/duolinux-v0.1.0-duol-sd.img.xz` |
| duolinux v0.1.0 uncompressed `.img` | `9a7fe806ecc7fabb28fc8ddb85d6d3b197effae07dfdbdd26da1fc2aa4c602db` | ~12.2 GiB | `/workspace/duolite-sd/downloads/duolinux-v0.1.0-duol-sd.img` |
| ALARM tarball | (see the file on the box) | ~0.8 GiB | `/workspace/duolite-sd/downloads/ArchLinuxARM-aarch64-latest.tar.gz` |
| Stage B rebuild 2026-12-10 `alarm-duolite-sd.img` | `f8f52bd05b4d336aac9c9a09f5600b4cbaff084569fba1c5d757b78a1d40f3c6` | 8 GiB | `~/duolite-sd/work/alarm-duolite-sd.img` on zx01 |
| Stage B rebuild 2026-12-10 `alarm-duolite-sd.img.xz` | `06da9b7cae220e5efc735ec21491c01e27330016a918c187dd9cdefd8ad2aa45` | ~980 MiB | `~/duolite-sd/work/alarm-duolite-sd.img.xz` on zx01 |
| Stage B rebuild 2026-12-10 `alarm-duolite-sd.img.bmap` | `21a61877c45993fb8cc5eac54f019ff73371b3c0ea70caaeea3609dd0b183b77` | | `~/duolite-sd/work/alarm-duolite-sd.img.bmap` on zx01 |
| Stage B rebuild 2026-12-10 `alarm-duolite-sd.img` | `753d23811f1801d32f7b6370c8f5b9925237d8be6fe70eb4d37ee8f66ef82f4e` | 8 GiB | `~/duolite-sd/work/alarm-duolite-sd.img` on zx01 |
| Stage B rebuild 2026-12-10 `alarm-duolite-sd.img.xz` | `1fbfa76affecba9c61348782347bc74a366c293c38529e0640f7e0d82ef068c9` | ~980 MiB | `~/duolite-sd/work/alarm-duolite-sd.img.xz` on zx01 |
| Stage B rebuild 2026-12-10 `alarm-duolite-sd.img.bmap` | `f216e106170eea9e89c8b15048d90e7baa39cd9ef6afdacfe3bc9c1dd6354712` | | `~/duolite-sd/work/alarm-duolite-sd.img.bmap` on zx01 |

The 2026-12-10 rebuild folds in the live fixes from
`docs/image-build-todo.md` (quiet boot/fan, duodeck, lock screen, key-only
sshd, Tailscale) and was flashed to the zx01 test SD card (`/dev/sdb`) and
verified offline. It has not been boot-tested; Omarchy stage2 is still
pending. The build workspace moved from `/workspace/duolite-sd/` to
`~/duolite-sd/` on zx01; `guard_path` allows both roots.

Checksum files on the box: `/workspace/duolite-sd/work/SHA256SUMS`,
`/workspace/duolite-sd/downloads/SHA256SUMS`,
`/workspace/duolite-sd/downloads/stageA.sha256`.

## Skipped on purpose

- `downloads/` and `work/` images, firmware trees, split parts
- `ref/omarchy` and `ref/omarchy-iso` (upstream checkouts)
- `scripts/partA.sh` / `partB.sh` (earlier splits; superseded by `build-alarm-duolite.sh`)
- `scripts/ds-*.raw.md`, `dsflash-*.raw.md`, empty `ds*.log` (generation intermediates)
- `watch-stage2.sh` / `watch-stage2.out`, `touchcap.out`
- `quiet-fan/*.log`

This repository does not redistribute vendor firmware blobs.
