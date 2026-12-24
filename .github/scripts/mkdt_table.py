#!/usr/bin/env python3
"""Wrap a raw flattened device tree in a single-entry Android dt_table v0."""

import struct
import sys

FDT_MAGIC = 0xD00DFEED
DT_TABLE_MAGIC = 0xD7B7AB1E
HEADER_SIZE = 32
ENTRY_SIZE = 32


def main() -> int:
    if len(sys.argv) < 3 or len(sys.argv) > 5:
        print(
            f"usage: {sys.argv[0]} <input.dtb> <output.img> [dt_id] [revision]",
            file=sys.stderr,
        )
        return 2

    src, dst = sys.argv[1], sys.argv[2]
    dt_id = int(sys.argv[3], 0) if len(sys.argv) > 3 else 0
    revision = int(sys.argv[4], 0) if len(sys.argv) > 4 else 0

    with open(src, "rb") as f:
        dt = f.read()

    if len(dt) < 4 or struct.unpack(">I", dt[:4])[0] != FDT_MAGIC:
        print(f"error: {src} is not a raw device tree blob", file=sys.stderr)
        return 1

    entries_offset = HEADER_SIZE
    dt_offset = HEADER_SIZE + ENTRY_SIZE
    total_size = dt_offset + len(dt)

    header = struct.pack(
        ">8I",
        DT_TABLE_MAGIC,
        total_size,
        HEADER_SIZE,
        ENTRY_SIZE,
        1,  # dt_entry_count
        entries_offset,
        2048,  # page_size
        0,  # version
    )
    entry = struct.pack(
        ">8I",
        len(dt),
        dt_offset,
        dt_id,
        revision,
        0,
        0,
        0,
        0,
    )

    with open(dst, "wb") as f:
        f.write(header)
        f.write(entry)
        f.write(dt)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
