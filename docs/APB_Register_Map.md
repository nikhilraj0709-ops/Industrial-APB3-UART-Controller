# APB3 register map

Source: [uart_apb_irq_prog.sv](../rtl/uart_apb_irq_prog.sv), [uart_irq_controller.sv](../rtl/uart_irq_controller.sv). Byte offsets; 32-bit data. RO = read only, WO = write only, RW = read/write, W1C = write one to clear.

| Offset | Register | Access | Meaning |
|---|---|---|---|
| 0x000 | TX_DATA | WO | Bits 7:0 enqueue TX byte; wait while not ready |
| 0x004 | RX_DATA | RO | Bits 7:0 dequeue RX byte on successful read; empty read errors |
| 0x008 | CONTROL | RW | Independent TX/RX parity and stop settings |
| 0x00C | STATUS | RO | Busy, FIFO and error flags |
| 0x010 | FIFO_STATUS | RO | TX count [15:0], RX count [31:16] |
| 0x014 | ERROR_STATUS | RO/W1C | Sticky errors [4:0] |
| 0x018 | IRQ_ENABLE | RW | Interrupt enable mask [10:0] |
| 0x01C | IRQ_STATUS | RO | Raw level and sticky event status [10:0] |
| 0x020 | IRQ_CLEAR | WO | Clear sticky event sources [10:0] |
| 0x024 | VERSION | RO | 0x00010002 |
| 0x028 | BAUD_CONFIG | RW | Write requested baud; read active baud |
| 0x02C | BAUD_ACTIVE | RO | Active baud |
| 0x030 | BAUD_STATUS | RO | Bit 0: configuration idle |

## CONTROL

| Bits | Field |
|---|---|
| 1:0 | TX parity mode |
| 2 | TX two stop bits |
| 4:3 | RX parity mode |
| 5 | RX two stop bits |
| 31:6 | Reserved |

Reset CONTROL is zero. Parity encodings used here: 0 none, 1 even, 2 odd. Set each stop bit field to 1 for two stop bits. For matching TX/RX formats, use 0x00 (8N1), 0x24 (8N2), 0x09 (8E1), 0x2D (8E2), 0x12 (8O1), 0x36 (8O2).

## STATUS

| Bit | Field |
|---:|---|
| 0 | TX busy |
| 1 | RX busy |
| 2 | UART busy |
| 3 | TX FIFO full |
| 4 | TX FIFO empty |
| 5 | RX FIFO full |
| 6 | RX FIFO empty |
| 7 | TX FIFO almost full |
| 8 | TX FIFO almost empty |
| 9 | RX FIFO almost full |
| 10 | RX FIFO almost empty |
| 11 | RX pending |
| 12 | TX ready |
| 13 | RX valid |
| 14 | Any sticky error |

## ERROR_STATUS and interrupts

ERROR_STATUS bits 0–4 correspond to parity, framing, overrun, false start and internal FIFO error. Hardware event set takes priority over concurrent W1C. IRQ_ENABLE resets to zero; raw IRQ_STATUS is independent of that mask.

| IRQ bit | Source | Type |
|---:|---|---|
| 0 | TX FIFO empty | Level |
| 1 | TX FIFO almost empty | Level |
| 2 | TX complete | Sticky event |
| 3 | RX data available | Level |
| 4 | RX FIFO almost full | Level |
| 5 | RX FIFO full | Level |
| 6 | Parity error | Sticky event |
| 7 | Framing error | Sticky event |
| 8 | Overrun | Sticky event |
| 9 | False start | Sticky event |
| 10 | Internal FIFO error | Sticky event |

Level mask = 0x03B; event mask = 0x7C4. IRQ is the OR of enabled raw status sources, suppressed during reset. IRQ_CLEAR affects event sources only; hardware set has priority. ERROR_STATUS and IRQ event state are distinct.

## APB behavior

Use a setup cycle (PSEL=1, PENABLE=0) followed by access (PENABLE=1). Keep address, direction and write data stable until PREADY=1. Sample PSLVERR on completion. Unsupported addresses or directions return PSLVERR; TX writes wait on backpressure. BAUD_CONFIG accepts a nonzero baud up to floor(CLK_FREQ_HZ/16) only while configuration is idle. An invalid request returns PSLVERR. Poll BAUD_STATUS and read BAUD_ACTIVE after a successful write. Software must handle timeout/error and avoid assuming a continuous RX stream can be serviced without loss.
