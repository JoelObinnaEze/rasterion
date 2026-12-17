# Rasterion V2

A tile-based triangle renderer built in SystemVerilog for the Tang Nano 20K. A Raspberry Pi Pico H projects two intersecting meshes and sends triangles over SPI. The FPGA rasterizes them, resolves visibility with a depth buffer, and drives a physical monitor at **640×480 RGB565**.

[![Blue and orange meshes rotating and occluding each other on a monitor](media/rasterion-v2-preview.gif)](media/rasterion-v2-demo.mp4)

[Watch the six-second hardware demo](media/rasterion-v2-demo.mp4) · [Benchmarks and raw CSVs](docs/results/hardware/filtered/README.md) · [Architecture and build guide](docs/v2.md)

## Measured on hardware

| Workload | Board result |
| --- | --- |
| Rotating meshes | **59.9992 swaps/s** with selective writeback. Forced full writeback reached **29.9994 swaps/s**, just below the strict 30 target. |
| Fixed quarter-screen scene | **75% less color payload** per frame, from 614,400 to 153,600 bytes, with matching scanout CRCs. |
| Seeded SDRAM stress | **12,282 swaps in 600.0044 seconds** with zero SPI errors, memory errors, or active-video underflows. |

Gowin reported **5,866 LUTs** and **27 block RAMs**, with zero setup and hold violations. See the [post-route report](docs/results/v2-filtered-route.txt).

## How it works

```mermaid
flowchart LR
    Pico["Pico H<br/>Mesh transforms"] -->|"1 MHz SPI"| Setup["Triangle setup<br/>Fixed-point edges and depth"]
    Setup --> Tiles["16×16 tile rasterizer<br/>RGB565 plus depth"]
    Tiles -->|"Packed pixel pairs"| SDRAM["SDRAM double buffer"]
    SDRAM -->|"Burst reads"| Video["Scanout FIFO<br/>VBlank swap and TMDS"]
    Video --> Monitor["640×480 monitor"]
```

Each SDRAM buffer tracks which tiles held geometry the last time it was drawn. The rasterizer rewrites the current and previously occupied tiles, clearing trails left by moving geometry. A clock-domain crossing carries writes to the memory controller. The presenter waits for those writes to commit before swapping at VBlank. See [buffer ownership and timing](docs/v2.md#datapath).

## Verification

The regression includes **22 self-checking SystemVerilog testbenches**, two host C tests, and Python reference checks. The RTL tests cover shared edges, clipping, equal-depth ties, backpressure, and SPI through scanout. The board captures compare RGB565 scanout checksums with the reference, including the same scene drawn in forward and reverse order. The [benchmark report](docs/results/hardware/filtered/README.md) lists which frames were checked.

| Start here | Source |
| --- | --- |
| Rasterization | [Triangle setup](rtl/graphics/triangle_setup.sv) · [Tile renderer](rtl/graphics/tiled_renderer.sv) |
| Verification | [Python reference](sim/reference.py) · [Full-image RTL tests](sim/tb_tiled_renderer.sv) · [SPI-to-scanout test](sim/tb_rasterion.sv) |
| Display and memory | [SDRAM core](rtl/memory/sdram_framebuffer_core.sv) · [Memory arbiter](rtl/memory/framebuffer_arbiter.sv) · [Frame presenter](rtl/video/frame_presenter.sv) |
| Host and protocol | [Pico mesh demo](firmware/rp2040/src/scene.c) · [SPI commands and telemetry](docs/protocol.md) |

## Run it

The tested Windows toolchain uses PowerShell, Verilator 5.050 through MSYS2 UCRT64, Python 3, Gowin EDA Education 1.9.11.03, the Pico SDK, CMake, and ARM GCC. Set `GOWIN_ROOT` or `PICO_SDK_PATH` if those tools live outside the script defaults.

```powershell
pwsh -File scripts/test.ps1
pwsh -File scripts/build_sdram_scanout.ps1
pwsh -File scripts/build_pico_pong.ps1
```

Follow the [programming and demo procedure](docs/v2.md#run-the-demo) to load the FPGA SRAM and flash the mesh firmware to the Pico.

## Hardware

The build uses a Tang Nano 20K (GW2AR-LV18QN88C8/I7), Pico H, and an HDMI-connected monitor. The FPGA's in-package SDRAM stores two framebuffers. The onboard HDMI connector carries DVI-compatible TMDS.

| RP2040 | Direction at RP2040 | Signal | Tang Nano 20K | FPGA pin |
| --- | --- | --- | --- | --- |
| GP0 | Input | MISO | J6-8 | 27 |
| GP1 | Output | CS_N | J6-9 | 28 |
| GP2 | Output | SCLK | J6-10 | 25 |
| GP3 | Output | MOSI | J6-11 | 26 |
| GP4 | Input | READY | J6-12 | 29 |
| GND | - | Common ground | J6-20 | GND |

With power removed, connect the five 3.3 V signals and common ground. Power each board from its own USB connector and leave the power rails separate. [Wiring photo](media/rp2040-tang-nano-wiring.jpg).

## V1 baseline

V1 demonstrated rectangle rendering, SDRAM-backed scanout, and autonomous Pong. The original Pico Pong firmware also passed the SPI link check against the V2 bitstream. The transparent sprite renderer has simulation coverage and remains outside the hardware command path. [Pong video](media/pong-demo.mp4) · [Hardware bring-up](docs/bringup.md) · [V1 timing report](docs/results/v1-route.txt).

## License

[MIT](LICENSE). The vendor controller's origin is documented [separately](vendor/gowin/README.md).
