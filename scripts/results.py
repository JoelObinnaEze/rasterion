"""Validate one uninterrupted Pico CSV. Ignore two warm-up frames for rates."""
import csv
import math
import statistics
import sys
from pathlib import Path


def delta(a, b):
    return (a-b) & 0xffffffff


def summarize(rows):
    if len(rows)<5:
        raise ValueError("need two warm-up frames and at least three samples")
    mode, full = rows[0]["mode"],rows[0]["full"]
    bad = []
    for i,r in enumerate(rows):
        if (r["frame"],r["mode"],r["full"]) != (i,mode,full):
            raise ValueError("interrupted run or missing frame")
        if r["tiles"]+r["skipped"]!=1200 or r["bytes"]!=r["tiles"]*512:
            raise ValueError(f"frame {i} has inconsistent resolve counters")
        if r["input_bytes"]!=13+25*r["triangles"]:
            raise ValueError(f"frame {i} has inconsistent command size")
        if i and delta(r["swaps"],rows[i-1]["swaps"])!=1:
            raise ValueError(f"lost swap at frame {i}")
        if i and r["crc_seq"]!=rows[i-1]["seq"]:
            bad.append(f"unmatched scanout sequence at {i}")
        if i>=2:
            expected = 614400 if full or mode=="l" else 153600 if mode=="q" else None
            if expected and r["bytes"]!=expected:
                bad.append(f"payload mismatch at {i}")
            if mode=="q" and r["crc"]!=0xc242ba6e:
                bad.append(f"region CRC mismatch at {i}")
        if mode in ("m","r"):
            # CRC reports the previous submission. Row zero belongs to
            # the prior scene and is never used as a reference.
            if i==4 and r["crc"]!=0x10aa6114:
                bad.append("mesh frame 3 CRC mismatch")
            if i>128 and r["crc"]!=rows[i-128]["crc"]:
                bad.append(f"mesh repeat mismatch at {i}")
    # Use deltas between successive snapshots to tolerate counter rollovers.
    sample = rows[2:]
    pairs = list(zip(rows[1:-1],sample))
    def total(key):
        return sum(delta(b[key],a[key]) for a,b in pairs)
    us = total("us")
    if not us:
        raise ValueError("empty measurement window")
    seconds = us/1e6
    times = sorted(r["elapsed_us"]/1000 for r in sample)
    end = sample[-1]
    if any(r["underflows"] or r["memory_error"] or r["errors"] for r in rows):
        bad.append("nonzero run errors or underflows")
    result = dict(mode=mode,full=full,seconds=seconds,swaps=total("swaps"),
        fps=total("swaps")/seconds, refresh_hz=total("vblanks")/seconds,
        median_ms=statistics.median(times),p95_ms=times[math.ceil(.95*len(times))-1],
        max_ms=max(times),missed_30hz=sum(delta(b["us"],a["us"])>33334 for a,b in pairs),
        median_render_cycles=statistics.median(r["cycles"] for r in sample),
        median_delay_cycles=statistics.median(r["delay"] for r in sample),
        mean_bytes=statistics.mean(r["bytes"] for r in sample),
        read_MBps=4*total("reads")/us,write_MBps=sum(r["bytes"] for r in sample)/us,
        min_fifo=end["min_fifo"],peak=end["peak"],underflows=end["underflows"],
        errors=end["errors"],memory_error=end["memory_error"])
    if mode in ("m","r") and result["fps"]<30:
        bad.append("mesh rate below target")
    return result,bad


if __name__=="__main__":
    if len(sys.argv)<2:
        raise SystemExit("usage: python scripts/results.py run.csv [...]")
    failed = False
    for filename in sys.argv[1:]:
        with Path(filename).open(encoding="utf-8-sig",newline="") as f:
            rows = [{k:(v if k=="mode" else int(v)) for k,v in row.items()}
                    for row in csv.DictReader(f)]
        result, errors = summarize(rows)
        print(filename)
        for key,value in result.items():
            print(key,round(value,4) if isinstance(value,float) else value)
        if errors:
            print(len(errors),"checks failed",errors[:5])
            failed = True
    raise SystemExit(int(failed))
