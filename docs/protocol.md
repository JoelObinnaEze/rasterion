# Rasterion SPI protocol

## Electrical Contract

- SPI mode 0: clock idle low, sample MOSI on rising edges, change MISO on falling edges.
- Bytes are sent most-significant bit first.
- Each active-low chip-select interval contains exactly one packet.
- Initial SCLK is 1 MHz for reliable jumper-wire bring-up. Raise it only after
  CDC and hardware measurements pass.
- A separate active-high `READY` GPIO is sampled before chip select is asserted.
  `READY` guarantees room for one complete command; it never changes the packet
  already in flight and the FPGA never silently drops that packet.
- The V2 link samples SPI at 81 MHz. Two flip-flops synchronize each input.
  Clock and chip select must then agree across three samples to register an
  edge. Keep the 1 MHz clock and the setup and hold intervals used by the
  Pico firmware. A read-only snapshot can start with READY low. Keep CS high for at least
  the firmware's 2 µs gap between packets.

## Packet

| Byte | Field | Meaning |
| --- | --- | --- |
| 0 | Magic | `0xA5` |
| 1 | Opcode | Command identifier below |
| 2 | Length | Payload byte count |
| 3 | Sequence | Host-selected identifier, echoed in completion status |
| 4..N | Payload | Little-endian fields |
| N+1 | CRC-8 | Polynomial `0x07`, initial value `0x00`, over opcode through payload |

Chip select rising before the CRC aborts the packet and increments the protocol
error counter. Bad magic, opcode, length, or CRC also rejects the whole packet.

## Commands

| Opcode | Name | Payload |
| --- | --- | --- |
| `0x01` | `CLEAR` | `color:u16` |
| `0x02` | `DRAW_RECT` | `x:u16, y:u16, width:u16, height:u16, color:u16` |
| `0x03` | `DRAW_SPRITE` | `sprite_id:u16, x:u16, y:u16` |
| `0x04` | `PRESENT` | empty |
| `0x10` | `BEGIN_FRAME` | clear RGB565 u16, flags u8 |
| `0x11` | `DRAW_TRIANGLE` | 3 × (x s16, y s16, depth u16), flat RGB565 u16 |
| `0x12` | `END_FRAME` | empty |
| `0x13` | `ABORT_FRAME` | empty |

Legacy coordinates are unsigned. Triangle coordinates are signed sixteenths of a pixel. Unknown opcodes and noncanonical lengths are errors.
Commands enter the FIFO only after the complete packet and CRC validate.

## Status

MISO repeats the current status byte while MOSI sends a packet:

| Bit | Meaning |
| --- | --- |
| 0 | Ready for one complete packet |
| 1 | Graphics engine busy |
| 2 | Protocol error latched |
| 3 | Presentation pending |
| 7:4 | Protocol version (`0x1`) |

The normal packet status keeps version 1 for Pong. Admission takes place
after CS rises, so trailing bytes, a partial byte, or a bad CRC cannot alter
the frame. The command FIFO has four entries. A transport acknowledgement
means the packet reached the FIFO. The renderer executes commands in order.

BEGIN flag bit 0 forces full resolve. Other bits must be zero. A frame accepts
64 records including degenerates and offscreen triangles. Record 65 poisons
the frame. ABORT or a rejected END discards it. Drawing outside a frame,
nested BEGIN and legacy operations inside an open frame are rejected.
The next BEGIN executes only after abort, rejected poisoned END or swap.
The V1 sprite opcode still has no physical renderer dispatch.

## Snapshot transaction

With CS held low transmit `5A` and 60 zero bytes. Discard the first MISO byte
(the ordinary status). The next 60 bytes are frozen at synchronized CS
assertion. Read transactions neither enqueue commands nor clear errors.
All multibyte fields are unsigned little endian. The offset excludes the
discarded byte.

| Offset | Bytes | Value |
| --- | ---: | --- |
| 0 | 1 | Snapshot layout 2 |
| 1 | 1 | Bits 0–4 open, busy, poisoned, swap pending, draw allowed |
| 2 | 1 | Last packet accepted into FIFO |
| 3 | 1 | Last command consumed by V2 |
| 4 | 1 | Result for byte 3, 0 OK, 1 state or flags, 2 capacity, 3 mixed legacy |
| 5 | 1 | Last completed V2 END sequence |
| 6 | 2 | Saturating link error count |
| 8 | 1 | Triangles in completed frame |
| 9 | 2 | Command bytes including headers and CRCs, 13 + 25 per triangle |
| 11 | 4 | Render clocks from seal through observed final commit, or drain if empty |
| 15 | 2 | Resolved tiles. Skipped equals 1,200 minus resolved |
| 17 | 3 | Committed color bytes, four per packed write |
| 20 | 4 | Render timestamp when swap and prefill completion reached V2 |
| 24 | 4 | Physical swaps at VBlank, including legacy |
| 28 | 4 | Accepted 32-bit scanout beats, including prefill |
| 32 | 2 | Minimum active FIFO pixels since reset, initially 65535 |
| 34 | 2 | Peak controller clocks from eligible refill request to first response, saturates |
| 36 | 4 | Active-video starvation episodes since reset |
| 40 | 4 | CRC-32 of last scanned RGB565 image, low byte first, zlib order |
| 44 | 1 | Reserved |
| 45 | 1 | Sequence associated with CRC |
| 46 | 2 | Bit 0 sticky memory protocol error |
| 48 | 4 | Controller timestamp at observed VBlank swap pulse |
| 52 | 4 | VBlank count |
| 56 | 4 | Render clocks from final commit observation through swap acknowledgement |

Bytes 8–23 and 56–59 update together with byte 5. Check for an increment
in the swap counter as well as matching sequence because 8-bit IDs wrap.
Match a CRC to byte 45. At a new swap it usually describes the prior frame.
The memory snapshot can lag by one 32-controller-cycle sampling interval
plus synchronization. Poll until both counters agree. Read execution errors
before sending the next command when diagnosing a rejected packet.

All free-running counters wrap modulo their width except the indicated
saturating fields and sticky errors. Reset the FPGA for a fresh hardware
run. Clock rates are nominally 81 MHz render and 162 MHz controller. Use
modular differences in one clock domain. Never subtract timestamps from
different domains. The Pico records independent microsecond timestamps.
