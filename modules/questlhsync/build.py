"""Validate the checked-in arm64 payloads for gxr_questlhsync.

QuestLHSync produces `lhsyncd` and `lhsight-gxr` with
`python magisk/build_module.py galaxy_xr`; the resulting binaries are committed
under `module/bin/`. This hook runs after the module source is staged and
verifies the payloads before packaging.

    python -m tools.build questlhsync
"""

from __future__ import annotations

import os
import re
import sys
from pathlib import Path

PAYLOADS = ("lhsyncd", "lhsight-gxr")
EM_AARCH64 = 183


def is_arm64_elf(data: bytes) -> bool:
    return (
        len(data) >= 64
        and data[:4] == b"\x7fELF"
        and data[4] == 2  # ELFCLASS64
        and data[5] == 1  # ELFDATA2LSB
        and int.from_bytes(data[18:20], "little") == EM_AARCH64
    )


def main() -> int:
    stage = Path(os.environ.get("GXR_STAGE_DIR", ""))
    if not stage.is_dir():
        print("build.py: GXR_STAGE_DIR is not set; run through python -m tools.build", file=sys.stderr)
        return 1

    daemon = stage / "bin" / "lhsyncd"
    if not daemon.is_file():
        print(f"build.py: missing {daemon}; commit the QuestLHSync build under module/bin/", file=sys.stderr)
        return 1
    # The daemon, not the reader, is what looks up lhsight-gxr.
    daemon_data = daemon.read_bytes()
    # common.sh repeats galaxy_xr.c's CAL_FIRMWARE to warn about an untested
    # build. The string is in the binary; catch the two drifting apart here.
    common = (stage / "common.sh").read_text(encoding="utf-8")
    firmware = re.search(r"^CAL_FIRMWARE=(\S+)\s*$", common, re.MULTILINE)
    if firmware is None:
        print("build.py: common.sh has no CAL_FIRMWARE=... line", file=sys.stderr)
        return 1
    if firmware.group(1).encode("ascii") not in daemon_data:
        print(
            f"build.py: CAL_FIRMWARE={firmware.group(1)} is not in lhsyncd; update common.sh and galaxy_xr.c together",
            file=sys.stderr,
        )
        return 1
    for name in PAYLOADS:
        source = stage / "bin" / name
        if not source.is_file():
            print(f"build.py: missing {source}; commit the QuestLHSync build under module/bin/", file=sys.stderr)
            return 1
        data = source.read_bytes()
        if not is_arm64_elf(data):
            print(f"build.py: {source} is not an arm64 ELF", file=sys.stderr)
            return 1
        print(f"bin/{name}: {len(data)} bytes")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
