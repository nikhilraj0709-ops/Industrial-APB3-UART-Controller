# RTL waveform gallery

Original Vivado screenshots selected by visual review. Except the recovered FIFO recordings, these are historical module/integration recordings; they are not evidence that the final corrected TX revision was used. Screenshots are representative, not independent proof of all checks. See the regression logs and Waveform Explorer for recorded databases.

## Tx serial frame

Configurable transmitter: serial output, baud tick and TX handshake activity.

![Configurable transmitter: serial output, baud tick and TX handshake activity.](../media/rtl_tx_serial_frame.png)

## Tx payload sequence

Configurable transmitter: successive payloads and frame activity.

![Configurable transmitter: successive payloads and frame activity.](../media/rtl_tx_payload_sequence.png)

## Rx frame sequence

Receiver serial activity, decoded data and receive-valid indications.

![Receiver serial activity, decoded data and receive-valid indications.](../media/rtl_rx_frame_sequence.png)

## Rx frame detail

Detailed receiver timing with oversampling tick and receive handshake.

![Detailed receiver timing with oversampling tick and receive handshake.](../media/rtl_rx_frame_detail.png)

## Baud tick sequence

Baud and oversampling tick activity with interval counters.

![Baud and oversampling tick activity with interval counters.](../media/rtl_baud_tick_sequence.png)

## Baud tick interval detail

Detailed tick timing and verification counter values.

![Detailed tick timing and verification counter values.](../media/rtl_baud_tick_interval_detail.png)

## Fifo regression overview

Recovered waveform: depth-2 FIFO activity over the 104.446 us regression.

![Recovered waveform: depth-2 FIFO activity over the 104.446 us regression.](../media/rtl_fifo_regression_overview.png)

## Fifo full empty handling

Recovered depth-2 FIFO waveform: occupancy changes and overflow/underflow indications.

![Recovered depth-2 FIFO waveform: occupancy changes and overflow/underflow indications.](../media/rtl_fifo_full_empty_handling.png)

## Fifo data ordering

Recovered depth-2 FIFO clock-level data, accepted read/write events and full/empty flags.

![Recovered depth-2 FIFO clock-level data, accepted read/write events and full/empty flags.](../media/rtl_fifo_data_ordering.png)

## Full duplex payload sequence

Independent transmit and receive configuration and payload activity.

![Independent transmit and receive configuration and payload activity.](../media/rtl_full_duplex_payload_sequence.png)

## Full duplex serial operation

Detailed TX and RX serial transitions and handshakes.

![Detailed TX and RX serial transitions and handshakes.](../media/rtl_full_duplex_serial_operation.png)

## Full duplex regression counters

Testbench verification counters and masks at completion; consult logs for interpretation.

![Testbench verification counters and masks at completion; consult logs for interpretation.](../media/rtl_full_duplex_regression_counters.png)

## Buffered uart payload sequence

Buffered UART randomized payload and configuration activity.

![Buffered UART randomized payload and configuration activity.](../media/rtl_buffered_uart_payload_sequence.png)

## Buffered uart serial transfer

Buffered UART serial and data handshake activity at a closer zoom.

![Buffered UART serial and data handshake activity at a closer zoom.](../media/rtl_buffered_uart_serial_transfer.png)

## Apb3 directed register access

Directed APB register access with UART serial activity.

![Directed APB register access with UART serial activity.](../media/rtl_apb3_directed_register_access.png)

## Apb3 directed transaction detail

Detailed directed APB transactions, serial and interrupt activity.

![Detailed directed APB transactions, serial and interrupt activity.](../media/rtl_apb3_directed_transaction_detail.png)

## Apb3 random transactions

Random APB transactions, data and serial activity.

![Random APB transactions, data and serial activity.](../media/rtl_apb3_random_transactions.png)

## Apb3 random transaction detail

Closer view of randomized APB and UART signals.

![Closer view of randomized APB and UART signals.](../media/rtl_apb3_random_transaction_detail.png)

## Irq randomized events

Random interrupt-controller stimulus, status and reference-model signals.

![Random interrupt-controller stimulus, status and reference-model signals.](../media/rtl_irq_randomized_events.png)

## Irq status clear detail

Detailed interrupt status, pending and clear-related signal activity.

![Detailed interrupt status, pending and clear-related signal activity.](../media/rtl_irq_status_clear_detail.png)

## Rx assertion regression

Receiver assertion-test waveform with testbench counters.

![Receiver assertion-test waveform with testbench counters.](../media/rtl_rx_assertion_regression.png)

## Rx assertion frame detail

Closer receiver waveform and assertion-test counters.

![Closer receiver waveform and assertion-test counters.](../media/rtl_rx_assertion_frame_detail.png)

## Rx coverage regression

Receiver coverage-test stimulus and verification counters.

![Receiver coverage-test stimulus and verification counters.](../media/rtl_rx_coverage_regression.png)

## Rx coverage frame detail

Detailed receiver coverage-test frame and counter activity.

![Detailed receiver coverage-test frame and counter activity.](../media/rtl_rx_coverage_frame_detail.png)

## Evidence limitations

The corrected gapless TX dedicated screenshot was not established in the supplied review archive. Do not relabel the historical configurable TX screenshots as corrected TX. FIFO recording contains the selected internal signal histories; unsupported HDL objects may not have been logged.
