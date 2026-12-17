"""Cross-check Pico capture CRCs against the linear model after scripts/test.ps1."""
import csv
import sys
from functools import lru_cache
from pathlib import Path

from mesh import scene
from reference import image_crc, render


@lru_cache(None)
def expected(mode, frame):
    return image_crc(render(*scene(mode, frame)))


def check(path):
    with path.open(encoding="utf-8-sig", newline="") as f:
        rows = list(csv.DictReader(f))
    mode = rows[0]["mode"]
    full = rows[0]["full"]
    key = mode.upper() if full == "1" else mode
    # Row 0 belongs to the previous scene. Row i+1 carries frame i.
    crcs = []
    checked = 0
    for i, (sent, scanned) in enumerate(zip(rows, rows[1:])):
        if (sent["frame"], scanned["frame"], scanned["mode"], scanned["full"],
            scanned["crc_seq"]) != (str(i), str(i+1), mode, full, sent["seq"]):
            raise ValueError(f"{path} lost association at frame {i}")
        crc = int(scanned["crc"])
        crcs.append(crc)
        # Fully render representative frames of the two high-overdraw scenes.
        if mode in ("l", "s") and i not in (0, 1, len(rows)-2):
            continue
        index = 0 if mode == "q" else i % 128 if mode in ("m", "r") else i
        ref = expected(mode, index)
        if crc != ref:
            raise ValueError(f"{key} frame {i} got {crc:08x}, expected {ref:08x}")
        checked += 1
    if not checked:
        raise ValueError(f"{path} has no completed scanout")
    print(f"{key} matched {checked} reference CRCs", flush=True)
    return key, crcs


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("usage: python sim/check_scanout.py run.csv [...]")
    captures = {}
    for name in sys.argv[1:]:
        key, crcs = check(Path(name))
        if key in captures:
            raise ValueError(f"duplicate capture for {key}")
        captures[key] = crcs
    for mode in ("q", "m", "v", "l", "r", "s"):
        if mode in captures and mode.upper() in captures:
            a, b = captures[mode], captures[mode.upper()]
            for i, (x, y) in enumerate(zip(a, b)):
                if x != y:
                    raise ValueError(f"{mode} writeback modes disagree at frame {i}")
            print(f"{mode} matched {min(len(a), len(b))} paired CRCs")
