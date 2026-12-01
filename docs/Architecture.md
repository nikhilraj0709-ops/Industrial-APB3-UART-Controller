# RTL architecture

The active IP top is `uart_apb_irq_prog`. The final FPGA demonstration top is `uart_boolean_demo` in `hardware/final_board`. All active IP logic is clocked by PCLK; baud and oversampling ticks are enables, not separate clocks. External RX is asynchronous and must be treated accordingly.

## Functional block diagram

![Industrial APB3 UART Controller architecture](../media/uart_controller_architecture.svg)

The diagram illustrates functional data and event paths. The source hierarchy below identifies the actual RTL module integration.

## Active source hierarchy

```mermaid
flowchart TD
    A[uart_apb_irq_prog] --> B[uart_buffered_prog]
    A --> Q[uart_irq_controller]
    B --> T[uart_sync_fifo - TX]
    B --> R[uart_sync_fifo - RX]
    B --> D[uart_full_duplex_prog]
    D --> G[uart_baud_programmable]
    D --> X[uart_tx_configurable]
    D --> Y[uart_rx_configurable]
```

| Active source | Responsibility |
|---|---|
| [uart_apb_irq_prog](../rtl/uart_apb_irq_prog.sv) | APB decoding, register state, transfer handshake and error capture |
| [uart_buffered_prog](../rtl/uart_buffered_prog.sv) | TX/RX FIFO integration and configuration idle gating |
| [uart_full_duplex_prog](../rtl/uart_full_duplex_prog.sv) | Independent TX/RX paths and shared programmable baud timing |
| [uart_baud_programmable](../rtl/uart_baud_programmable.sv) | Fractional 16x oversampling and baud tick generation |
| [uart_tx_configurable](../rtl/uart_tx_configurable.sv) | 8-bit serialization, parity, stop bits and gapless handoff |
| [uart_rx_configurable](../rtl/uart_rx_configurable.sv) | RX synchronization, oversampling, majority decision, framing and errors |
| [uart_sync_fifo](../rtl/uart_sync_fifo.sv) | Parameterized synchronous buffering, occupancy and boundary flags |
| [uart_irq_controller](../rtl/uart_irq_controller.sv) | Level and sticky event interrupts, masking and W1C |

## Interfaces and configuration

Default CLK_FREQ_HZ = 100,000,000, BAUD_RATE = 115,200, TX_FIFO_DEPTH = RX_FIFO_DEPTH = 16. APB3 address is 12 bits, data is 32 bits; UART payload is 8 bits. The TX and RX parity/stop settings are independent. Supported conventional formats are 8N1, 8N2, 8E1, 8E2, 8O1 and 8O2. RX uses 16x oversampling with majority samples at positions 6, 7 and 8 and decision at 9. Baud reconfiguration is accepted only under the implemented idle and range guards.

## Data flow

An accepted TX_DATA write pushes a byte to the TX FIFO. PREADY stalls a write if the FIFO cannot accept it. The serializer consumes queued data, producing start, data, optional parity and stop bits. The corrected TX permits next-frame handoff at the final stop boundary; ready and busy can overlap. On RX, the decoder delivers data to the RX FIFO, which software drains via RX_DATA. Sticky errors and raw/masked interrupt status provide observability; software clearing does not suppress a still-active level interrupt.

The seven other RTL files in `rtl/` are earlier design variants, not part of the final eight-file IP build. The original TX is preserved separately. The board wrapper configures the IP through its APB interface and echoes received bytes; it is a demonstration host, not an external APB master interface exposed on board pins.

See [register map](APB_Register_Map.md), [verification](Verification.md) and [limitations](Known_Limitations.md).
