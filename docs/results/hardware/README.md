# Tang Nano 20K measurements · 2026-12-16

The [final SPI-filtered build](filtered/README.md) completed the ten-minute
seeded test. The table below records the earlier SDRAM-fix benchmark.

[Build 12305d0 and commands](../../v2.md#evidence). Each CSV includes two warm-up frames excluded from rates. The [scanout checker](../../../sim/check_scanout.py) compares the previous sequence's CRC with the linear model and pairs frames across modes.

| Scene | Selective swaps/s | Forced swaps/s | Matching paired CRCs |
| --- | ---: | ---: | ---: |
| Fixed quarter screen | 60.0012 | 29.9998 | 601/601 |
| Rotating meshes | 59.9987 | 29.9994 | 601/601 |
| Reverse order | 60.0008 | — | — |
| Motion and background changes | 56.4992 | 29.9993 | 601/601 |
| Four full-screen layers | 15.0000 | 15.0002 | 301/301 |

All nine completed runs had zero underflows. The fixed scene committed 153,600 vs 614,400 bytes per frame. The forced mesh run missed the strict 30 swaps/s target. Both mesh orders matched their respective reference sequences. For layers the reference check samples the first two and last available images.

An earlier motion capture and the separate seeded stress run stopped on SPI errors. The latter recorded 1,147 rows before failure. The interrupted runs are excluded from this table.

```powershell
pwsh -File scripts/test.ps1
$files = (Get-ChildItem docs/results/hardware/*.csv).FullName
python -B sim/check_scanout.py $files
python -B scripts/results.py $files
```

The last command reports the forced mesh rate miss and exits nonzero.
