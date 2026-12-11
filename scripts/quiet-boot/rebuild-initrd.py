#!/usr/bin/env python3
"""Rebuild the duolinux initrd.img with a silent /duo-init.

The running init script comes from the cpio inside /boot/initrd.img
(rdinit=/duo-init resolves there first), NOT from the rootfs. This
tool parses the gzip(newc) image, replaces the data of the `duo-init`
and `init` entries with the given script, and re-emits every other
entry byte-identically (headers, modes, device nodes such as
dev/console). Output is gzip level 9 with a zeroed header mtime.

Usage: rebuild-initrd.py <in.img> <out.img> <duo-init-source>
Run it on the dev host; installing the result to /boot is a separate
root step (keep a .bak copy of the current initrd.img first).
"""
import gzip
import io
import sys

HEADER = 110
MAGIC = b"070701"
FIELDS = 13


def pad4(n):
    return (4 - n % 4) % 4


def parse(data):
    entries = []
    off = 0
    while True:
        hdr = data[off:off + HEADER]
        if len(hdr) < HEADER or hdr[:6] != MAGIC:
            raise SystemExit(f"bad cpio header at offset {off}: {hdr[:6]!r}")
        vals = [int(hdr[6 + i * 8:6 + (i + 1) * 8], 16) for i in range(FIELDS)]
        namesize = vals[11]
        filesize = vals[6]
        name = data[off + HEADER:off + HEADER + namesize - 1].decode()
        pos = off + HEADER + namesize + pad4(HEADER + namesize)
        body = data[pos:pos + filesize]
        entries.append((vals, name, body))
        off = pos + filesize + pad4(filesize)
        if name == "TRAILER!!!":
            break
    return entries


def emit(entries, out):
    for vals, name, body in entries:
        vals = list(vals)
        vals[6] = len(body)          # filesize
        vals[12] = 0                 # check (070701: unused)
        nameb = name.encode() + b"\0"
        vals[11] = len(nameb)        # namesize
        hdr = MAGIC + b"".join(f"{v:08x}".encode() for v in vals)
        out.write(hdr)
        out.write(nameb)
        out.write(b"\0" * pad4(HEADER + len(nameb)))
        out.write(body)
        out.write(b"\0" * pad4(len(body)))


def main():
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    src, dst, script = sys.argv[1:4]
    new_body = open(script, "rb").read()
    with open(src, "rb") as f:
        entries = parse(gzip.decompress(f.read()))
    replaced = []
    for i, (vals, name, body) in enumerate(entries):
        if name in ("duo-init", "init"):
            entries[i] = (vals, name, new_body)
            replaced.append(name)
    if sorted(replaced) != ["duo-init", "init"]:
        raise SystemExit(f"expected duo-init+init entries, replaced: {replaced}")
    buf = io.BytesIO()
    emit(entries, buf)
    with open(dst, "wb") as f:
        f.write(gzip.compress(buf.getvalue(), compresslevel=9, mtime=0))
    print(f"{dst}: {len(entries)} entries, replaced {replaced}, "
          f"script {len(new_body)} bytes")


if __name__ == "__main__":
    main()
