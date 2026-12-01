`timescale 1ns / 1ps

module uart_rx_assertions (
    input logic clk,
    input logic rst_n,

    input logic [7:0] rx_data,

    input logic rx_valid,
    input logic rx_ready,
    input logic rx_busy,

    input logic framing_error,
    input logic overrun_error,
    input logic false_start
);

    // A01: Unread data must remain stable

    property p_data_stability;
        @(posedge clk)
        disable iff (!rst_n)
        rx_valid && !rx_ready
        |=> $stable(rx_data);
    endproperty

    A01_DATA_STABILITY:
        assert property (p_data_stability)
        else $error("A01: Unread data changed");

    // A02: Valid must remain asserted during stall

    property p_valid_hold;
        @(posedge clk)
        disable iff (!rst_n)
        rx_valid && !rx_ready
        |=> rx_valid;
    endproperty

    A02_VALID_HOLD:
        assert property (p_valid_hold)
        else $error("A02: RX valid dropped");

    // A03: Framing error pulse duration

    property p_framing_pulse;
        @(posedge clk)
        disable iff (!rst_n)
        framing_error |=> !framing_error;
    endproperty

    A03_FRAMING_PULSE:
        assert property (p_framing_pulse)
        else $error("A03: Framing error held");

    // A04: Overrun error pulse duration

    property p_overrun_pulse;
        @(posedge clk)
        disable iff (!rst_n)
        overrun_error |=> !overrun_error;
    endproperty

    A04_OVERRUN_PULSE:
        assert property (p_overrun_pulse)
        else $error("A04: Overrun error held");

    // A05: False start pulse duration

    property p_false_start_pulse;
        @(posedge clk)
        disable iff (!rst_n)
        false_start |=> !false_start;
    endproperty

    A05_FALSE_START_PULSE:
        assert property (p_false_start_pulse)
        else $error("A05: False start held");

    // A06: Mutually exclusive error events

    property p_error_exclusive;
        @(posedge clk)
        disable iff (!rst_n)
        $onehot0({
            framing_error,
            overrun_error,
            false_start
        });
    endproperty

    A06_ERROR_EXCLUSIVE:
        assert property (p_error_exclusive)
        else $error("A06: Multiple RX errors");

    // A07: Synchronous reset behavior

    property p_reset;
        @(posedge clk)
        !rst_n |=> (
            !rx_valid &&
            !rx_busy &&
            !framing_error &&
            !overrun_error &&
            !false_start &&
            rx_data == 8'h00
        );
    endproperty

    A07_RESET:
        assert property (p_reset)
        else $error("A07: Reset recovery failed");

    // A08: No unknown output after reset

    property p_known_outputs;
        @(posedge clk)
        disable iff (!rst_n)
        !$isunknown({
            rx_data,
            rx_valid,
            rx_busy,
            framing_error,
            overrun_error,
            false_start
        });
    endproperty

    A08_KNOWN_OUTPUTS:
        assert property (p_known_outputs)
        else $error("A08: Unknown RX output");

endmodule
