`timescale 1ns / 1ps

module uart_rx_configurable_negative_tb;

    logic clk = 0;
    logic rst_n = 0;

    logic [7:0] rx_data = 0;

    logic rx_valid = 0;
    logic rx_ready = 1;
    logic rx_busy = 0;

    logic parity_error = 0;
    logic framing_error = 0;
    logic overrun_error = 0;
    logic false_start = 0;

    always #5 clk = ~clk;

A01_DATA_STABILITY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            rx_valid && !rx_ready
            |=> $stable(rx_data)
        )
        else $error("A01: Unread data changed");

A02_VALID_STABILITY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            rx_valid && !rx_ready
            |=> rx_valid
        )
        else $error("A02: Pending valid dropped");

A03_PARITY_PULSE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            parity_error |=> !parity_error
        )
        else $error("A03: Parity error held");

A04_FRAMING_PULSE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            framing_error |=> !framing_error
        )
        else $error("A04: Framing error held");

A05_OVERRUN_PULSE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            overrun_error |=> !overrun_error
        )
        else $error("A05: Overrun error held");

A06_FALSE_START_PULSE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            false_start |=> !false_start
        )
        else $error("A06: False start held");

A07_ERROR_EXCLUSIVITY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            $onehot0({
                parity_error,
                framing_error,
                overrun_error,
                false_start
            })
        )
        else $error("A07: Multiple error flags");

A08_UNKNOWN_OUTPUT:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            !$isunknown({
                rx_data, rx_valid, rx_busy,
                parity_error, framing_error,
                overrun_error, false_start
            })
        )
        else $error("A08: Unknown RX output");

A09_RESET:
        assert property (
            @(posedge clk)
            !rst_n |=> (
                !rx_valid && !rx_busy &&
                rx_data == 8'h00 &&
                !parity_error &&
                !framing_error &&
                !overrun_error &&
                !false_start
            )
        )
        else $error("A09: Reset recovery failed");

    task automatic reset_checker;

        @(negedge clk);

        rst_n = 0;

        rx_data = 0;
        rx_valid = 0;
        rx_ready = 1;
        rx_busy = 0;

        parity_error = 0;
        framing_error = 0;
        overrun_error = 0;
        false_start = 0;

        repeat (3) @(negedge clk);

        rst_n = 1;

        repeat (2) @(negedge clk);

    endtask

    initial begin

        $display("====================================");
        $display("CONFIGURABLE RX NEGATIVE SVA TEST");
        $display("INTENTIONAL ERRORS EXPECTED");
        $display("====================================");

        // A01: Change unread data

        reset_checker();

        $display("INJECT A01");

        rx_valid = 1;
        rx_ready = 0;
        rx_data = 8'hA5;

        @(negedge clk);

        rx_data = 8'h5A;

        @(negedge clk);

        rx_ready = 1;

        repeat (2) @(negedge clk);

        // A02: Drop pending valid

        reset_checker();

        $display("INJECT A02");

        rx_valid = 1;
        rx_ready = 0;
        rx_data = 8'hA5;

        @(negedge clk);

        rx_valid = 0;

        repeat (2) @(negedge clk);

        // A03: Hold parity error

        reset_checker();

        $display("INJECT A03");

        parity_error = 1;

        repeat (2) @(negedge clk);

        parity_error = 0;

        // A04: Hold framing error

        reset_checker();

        $display("INJECT A04");

        framing_error = 1;

        repeat (2) @(negedge clk);

        framing_error = 0;

        // A05: Hold overrun error

        reset_checker();

        $display("INJECT A05");

        overrun_error = 1;

        repeat (2) @(negedge clk);

        overrun_error = 0;

        // A06: Hold false-start flag

        reset_checker();

        $display("INJECT A06");

        false_start = 1;

        repeat (2) @(negedge clk);

        false_start = 0;

        // A07: Simultaneous error flags

        reset_checker();

        $display("INJECT A07");

        parity_error = 1;
        framing_error = 1;

        @(negedge clk);

        parity_error = 0;
        framing_error = 0;

        // A08: Unknown RX output

        reset_checker();

        $display("INJECT A08");

        rx_data = 8'hxx;

        @(negedge clk);

        rx_data = 8'h00;

        // A09: Incorrect reset behavior

        reset_checker();

        $display("INJECT A09");

        rst_n = 0;

        @(negedge clk);

        rst_n = 1;
        rx_busy = 1;

        @(negedge clk);

        rx_busy = 0;

        repeat (3) @(negedge clk);

        $display("====================================");
        $display("ALL 9 NEGATIVE STIMULI EXECUTED");
        $display("CHECK ASSERTION FAILURE LOG");
        $display("====================================");

        $finish;

    end

    initial begin

        #10000;

        $fatal(1, "NEGATIVE TEST TIMEOUT");

    end

endmodule
