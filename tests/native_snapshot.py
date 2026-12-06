"""Check the native snapshot writer (native/src/snapshot.hpp) against tools/sav_snapshot.py, byte for byte.

    python tests/native_snapshot.py <snapshot_test.exe> <save .sav or .sav.gz> [more saves...]

Build snapshot_test.exe with native/Build.ps1 (it lands beside main.dll). Each save's resident block (the file from
offset 0x10) goes to the program with the save's own record set and the Materia menu flags; its text must equal
sav_snapshot.py's. Prints the program's timing line per save.
"""
from __future__ import annotations

import gzip
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import sav_snapshot  # noqa: E402

FLAGS = ",".join(str(sav_snapshot.MENU_FLAGS[m]) for m in range(7))


def main() -> int:
    exe, saves = str(pathlib.Path(sys.argv[1]).resolve()), sys.argv[2:]
    failures = 0
    with tempfile.TemporaryDirectory() as tmp:
        for save in saves:
            data = gzip.open(save).read() if save.endswith(".gz") else open(save, "rb").read()
            block = data[sav_snapshot.RESIDENT:]
            mode = block[sav_snapshot.MODE_OFFSET]
            path = pathlib.Path(tmp) / "block.bin"
            path.write_bytes(block)
            run = subprocess.run([exe, str(path), str(mode), FLAGS], capture_output=True)
            want = sav_snapshot.snapshot(block, mode).encode()
            name = pathlib.Path(save).name[:12]
            if run.returncode != 0 or run.stdout != want:
                failures += 1
                print(f"{name}: DIFFERS (exit {run.returncode}, {len(run.stdout)} vs {len(want)} bytes) {run.stderr.decode().strip()}")
                got_lines, want_lines = run.stdout.decode().split("\n"), want.decode().split("\n")
                for i, (a, b) in enumerate(zip(got_lines, want_lines)):
                    if a != b:
                        print(f"  line {i + 1}: native {a!r}\n           python {b!r}")
                        break
            else:
                print(f"{name}: same ({len(want)} bytes); {run.stderr.decode().strip()}")
    print("all same" if failures == 0 else f"{failures} differ")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
