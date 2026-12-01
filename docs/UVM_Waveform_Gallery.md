# UVM Waveform Gallery

Representative original Vivado 2025.1 screenshots from the eight primary UVM test categories (seed 20261129). The screenshots illustrate signal behavior; regression PASS results are established by simulation logs.

For recorded signal history and additional seeds, see [Waveform Explorer](Waveform_Explorer.md).

## Integrated

![Complete 51.735 us integrated recording: APB register accesses, serial activity and interrupt response.](../media/uvm_integrated_uart_overview.png)

Complete 51.735 us integrated recording: APB register accesses, serial activity and interrupt response.

![Late serial activity and APB TX_DATA access; interrupt activity is visible.](../media/uvm_integrated_serial_irq_detail.png)

Late serial activity and APB TX_DATA access; interrupt activity is visible.

## Smoke

![Complete 780 ns smoke recording showing APB read/write traffic.](../media/uvm_smoke_apb_overview.png)

Complete 780 ns smoke recording showing APB read/write traffic.

![Detailed APB baud configuration/readback and PSLVERR response.](../media/uvm_smoke_baud_error_response.png)

Detailed APB baud configuration/readback and PSLVERR response.

## Random

![Randomized register accesses, readback, and error response pulses.](../media/uvm_random_apb_transaction_sequence.png)

Randomized register accesses, readback, and error response pulses.

![Clock-level APB setup/access phases and register address transitions.](../media/uvm_random_apb_clock_level_detail.png)

Clock-level APB setup/access phases and register address transitions.

## Serial

![Complete 4.98336 ms serial regression recording.](../media/uvm_serial_regression_overview.png)

Complete 4.98336 ms serial regression recording.

![TX/RX transitions with readable hexadecimal TX write payloads.](../media/uvm_serial_tx_rx_payload_sequence.png)

TX/RX transitions with readable hexadecimal TX write payloads.

![Closer view of serial bit transitions and TX_DATA writes.](../media/uvm_serial_frame_detail.png)

Closer view of serial bit transitions and TX_DATA writes.

## Stress

![Complete 346.060 us stress recording showing RX activity and interrupts.](../media/uvm_stress_rx_regression_overview.png)

Complete 346.060 us stress recording showing RX activity and interrupts.

![IRQ enable access, reset pulse and subsequent RX activity.](../media/uvm_stress_irq_reset_recovery.png)

IRQ enable access, reset pulse and subsequent RX activity.

## TX Stress

![Complete 6.84168 ms TX stress recording.](../media/uvm_tx_stress_burst_overview.png)

Complete 6.84168 ms TX stress recording.

![APB stalls followed by continued TX activity after writes stop.](../media/uvm_tx_stress_fifo_drain.png)

APB stalls followed by continued TX activity after writes stop.

![Repeated PSEL/PENABLE activity with PREADY wait intervals.](../media/uvm_tx_stress_apb_backpressure.png)

Repeated PSEL/PENABLE activity with PREADY wait intervals.

## Reset

![Complete 115.990 us reset regression, showing reset pulses and TX activity.](../media/uvm_reset_regression_overview.png)

Complete 115.990 us reset regression, showing reset pulses and TX activity.

![APB and TX activity around a reset and subsequent recovery payload.](../media/uvm_reset_apb_tx_recovery.png)

APB and TX activity around a reset and subsequent recovery payload.

## RAL

![Complete 5.510 us register-model regression.](../media/uvm_ral_register_regression_overview.png)

Complete 5.510 us register-model regression.

![Baud configuration/active register accesses and PSLVERR pulse.](../media/uvm_ral_baud_configuration_error.png)

Baud configuration/active register accesses and PSLVERR pulse.

![Clock-level ERROR_STATUS and IRQ_CLEAR writes and IRQ_STATUS readback.](../media/uvm_ral_w1c_irq_readback.png)

Clock-level ERROR_STATUS and IRQ_CLEAR writes and IRQ_STATUS readback.

## Scope and limitations

These are selected views, not proof of exhaustive correctness. Individual functional coverage metrics are not merged project-wide coverage. The waveform database contains only recorded signals.
