`timescale 1ns / 1ps

module uart_tx_configurable_negative_tb;

    logic clk = 0;
    logic rst_n = 0;

    logic tx_ready = 1;
    logic tx_busy = 0;
    logic tx_serial = 1;
    logic tx_done = 0;

    always #5 clk = ~clk;

A01_READY_BUSY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            tx_ready == !tx_busy
        )
        else $error("A01: READY BUSY mismatch");

A02_DONE_PULSE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            tx_done |=> !tx_done
        )
        else $error("A02: DONE pulse too long");

A03_DONE_IDLE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            tx_done |-> (tx_ready &&
                         !tx_busy &&
                         tx_serial)
        )
        else $error("A03: Invalid completion");

A04_UNKNOWN_OUTPUT:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            !$isunknown({
                tx_ready,
                tx_busy,
                tx_serial,
                tx_done
            })
        )
        else $error("A04: Unknown TX output");

A05_IDLE_LINE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            tx_ready |-> tx_serial
        )
        else $error("A05: Idle line is not high");

    task automatic reset_checker;

        @(negedge clk);

        rst_n = 0;
        tx_ready = 1;
        tx_busy = 0;
        tx_serial = 1;
        tx_done = 0;

        repeat (3) @(negedge clk);

        rst_n = 1;

        repeat (2) @(negedge clk);

    endtask

    initial begin

        $display("====================================");
        $display("CONFIGURABLE TX NEGATIVE SVA TEST");
        $display("INTENTIONAL ERRORS EXPECTED");
        $display("====================================");

        // A01: Ready/busy mismatch

        reset_checker();

        $display("INJECT A01");

        tx_ready = 1;
        tx_busy = 1;

        @(negedge clk);

        tx_busy = 0;

        // A02: Done pulse longer than one cycle

        reset_checker();

        $display("INJECT A02");

        tx_done = 1;

        repeat (2) @(negedge clk);

        tx_done = 0;

        // A03: Invalid completion state

        reset_checker();

        $display("INJECT A03");

        tx_ready = 0;
        tx_busy = 1;
        tx_serial = 1;
        tx_done = 1;

        @(negedge clk);

        tx_done = 0;
        tx_ready = 1;
        tx_busy = 0;

        // A04: Unknown serial output while busy

        reset_checker();

        $display("INJECT A04");

        tx_ready = 0;
        tx_busy = 1;
        tx_serial = 1'bx;

        @(negedge clk);

        tx_serial = 1;

        // A05: Invalid idle line

        reset_checker();

        $display("INJECT A05");

        tx_serial = 0;

        @(negedge clk);

        tx_serial = 1;

        repeat (3) @(negedge clk);

        $display("====================================");
        $display("ALL 5 NEGATIVE STIMULI EXECUTED");
        $display("CHECK ASSERTION FAILURE LOG");
        $display("====================================");

        $finish;

    end

    initial begin

        #10000;

        $fatal(1, "NEGATIVE TEST TIMEOUT");

    end

endmodule
