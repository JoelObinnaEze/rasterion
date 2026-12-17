# Rasterion V2 final board results

The Tang Nano 20K and Pico H ran at the configured 1 MHz SPI setting.
The FPGA scanned out 640×480 RGB565 over its onboard HDMI connector.
The [build IDs and commands](../../../v2.md#evidence) identify the exact
bitstream and Pico UF2. The short tests used the same image as the stress
test and started after an FPGA reset.

## Short benchmarks

| Capture | Swaps | Swaps/s | Mean bytes/frame | Median / p95 / max latency (ms) | Intervals >33,334 µs |
| --- | ---: | ---: | ---: | ---: | ---: |
| [q](q-selective-20261216-190608-700.csv) | 1,200 | 60.0000 | 153,600 | 16.096 / 16.125 / 16.152 | 0 |
| [Q](q-full-20261216-190629-417.csv) | 600 | 29.9995 | 614,400 | 32.678 / 32.702 / 32.726 | 469 |
| [m](m-selective-20261216-190650-201.csv) | 1,200 | 59.9992 | 133,013.8 | 15.881 / 15.918 / 16.506 | 0 |
| [M](m-full-20261216-190710-962.csv) | 600 | 29.9994 | 614,400 | 32.461 / 33.059 / 33.090 | 126 |
| [r](r-selective-20261216-190731-740.csv) | 1,201 | 60.0001 | 132,998.9 | 15.881 / 15.911 / 16.493 | 0 |
| [v](v-selective-20261216-190752-480.csv) | 1,130 | 56.4983 | 90,535.6 | 16.098 / 32.096 / 32.705 | 49 |
| [V](v-full-20261216-190813-144.csv) | 600 | 29.9999 | 614,400 | 32.677 / 32.701 / 32.727 | 449 |
| [l](l-selective-20261216-190833-866.csv) | 301 | 14.9999 | 614,400 | 65.624 / 66.214 / 66.235 | 301 |
| [L](l-full-20261216-190854-689.csv) | 301 | 15.0003 | 614,400 | 65.625 / 66.216 / 66.231 | 301 |

`q/Q` is the fixed region, `m/M` the forward meshes, `r` the reverse
meshes, `v/V` moving geometry and clear-color changes, and `l/L` four
opaque full-screen layers. Uppercase forces a full resolve. All nine runs
recorded zero underflows, SPI errors and memory errors. The forced mesh
run was 0.0006 swaps/s below the strict 30 swaps/s target.

| Capture | Median render clocks | Median clocks to present | Read / write payload (MB/s) | Peak refill (controller clocks) |
| --- | ---: | ---: | ---: | ---: |
| q | 430,722 | 726,866.5 | 36.8640 / 9.2160 | 73 |
| Q | 1,692,055 | 816,184.5 | 36.8633 / 18.4317 | 73 |
| m | 505,306 | 522,462 | 36.8635 / 7.9807 | 86 |
| M | 1,836,633.5 | 543,542.5 | 36.8633 / 18.4317 | 87 |
| r | 505,172 | 524,430 | 36.8640 / 7.9799 | 87 |
| v | 153,477.5 | 1,000,958.5 | 36.8629 / 5.1151 | 87 |
| V | 1,691,784.5 | 811,840 | 36.8639 / 18.4319 | 87 |
| l | 3,797,019 | 1,282,946 | 36.8637 / 9.2159 | 87 |
| L | 3,797,097 | 1,283,029 | 36.8646 / 9.2162 | 87 |

The minimum active read FIFO occupancy was one pixel. The fixed-region,
mesh, and motion tests each matched CRCs for all 601 shared frames across
writeback modes. The four-layer test matched all 302 shared frames. Both mesh orders checked against their
own reference images. The fixed scene showed a 75% decrease in committed
color bytes at the same CRC. The four layers committed 614,400 bytes.
The modeled direct-write path would update 2,457,600 color bytes.

## Seeded SDRAM stress

[Raw CSV](s-full-20261216-185558-123.csv) for mode `S`, which draws seeded
overlapping geometry and forces all 1,200 tiles to resolve.

| Metric | Result |
| --- | ---: |
| Continuous window | 600.0044 s |
| Completed swaps | 12,282 |
| Swap rate | 20.4698/s |
| VBlank rate | 59.9996 Hz |
| Submission to acknowledgement, median / p95 / max | 49.028 / 49.629 / 49.669 ms |
| Median render / presentation delay | 2,442,388.5 / 1,280,409 render clocks |
| Intervals over 33,334 µs | 11,776 |
| Committed color payload per frame | 614,400 bytes |
| Scanout reads / committed color writes | 36.8637 / 12.5767 MB/s |
| Minimum active FIFO occupancy | 1 pixel |
| Peak refill latency | 95 controller clocks |
| Active underflows / SPI errors / memory errors | 0 / 0 / 0 |

All captured frames retired in order. The first two and last available
seeded images matched the software CRC. FIFO occupancy and refill latency
are extrema since FPGA reset. Payload rates exclude SDRAM bus overhead.
The 30 swaps/s target applies to the mesh workload. The seeded run
measures scanout service under sustained load.

## Reproduce the checks

```powershell
pwsh -File scripts/test.ps1
$files = (Get-ChildItem docs/results/hardware/filtered/*.csv).FullName
python -B sim/check_scanout.py $files
python -B scripts/results.py $files
```

The rate analyzer exits nonzero because the forced mesh run falls below the target. The independent scanout checker exits zero.
