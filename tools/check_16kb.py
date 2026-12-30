#!/usr/bin/env python3
"""检查 APK 内 .so 的 ELF LOAD 段对齐是否满足 Android 15+ 的 16KB 页要求。

用法: python check_16kb.py <apk路径> [so名过滤]
"""
import io
import struct
import sys
import zipfile

PAGE_16K = 16384


def load_align(data: bytes) -> int | None:
    """返回第一个 PT_LOAD 段的 p_align；非 ELF 返回 None。"""
    if data[:4] != b"\x7fELF":
        return None
    ei_class = data[4]
    if ei_class == 2:  # ELF64
        e_phoff = struct.unpack_from("<Q", data, 0x20)[0]
        e_phentsize = struct.unpack_from("<H", data, 0x36)[0]
        e_phnum = struct.unpack_from("<H", data, 0x38)[0]
        fmt = "<IIQQQQQQ"
    else:  # ELF32
        e_phoff = struct.unpack_from("<I", data, 0x1C)[0]
        e_phentsize = struct.unpack_from("<H", data, 0x2A)[0]
        e_phnum = struct.unpack_from("<H", data, 0x2C)[0]
        fmt = "<IIIIIIII"
    for i in range(e_phnum):
        off = e_phoff + i * e_phentsize
        ph = struct.unpack_from(fmt, data, off)
        p_type = ph[0]
        p_align = ph[-1]
        if p_type == 1:  # PT_LOAD
            return p_align
    return None


def main() -> int:
    apk = sys.argv[1]
    filt = sys.argv[2] if len(sys.argv) > 2 else ""
    zf = zipfile.ZipFile(apk)
    rows = []
    for name in zf.namelist():
        if not name.startswith("lib/") or not name.endswith(".so"):
            continue
        if filt and filt not in name:
            continue
        with zf.open(name) as f:
            head = f.read(4096)
        align = load_align(head)
        ok = align is not None and align >= PAGE_16K
        rows.append((name, align, ok))
    rows.sort()
    bad = [r for r in rows if not r[2]]
    for name, align, ok in rows:
        mark = "OK " if ok else "BAD"
        print(f"{mark} align={align if align is not None else 'n/a':>8}  {name}")
    print(f"\n合计 {len(rows)} 个 .so，未达 16KB 对齐: {len(bad)}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
