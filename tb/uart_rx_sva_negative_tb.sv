`timescale 1ns / 1ps

module uart_rx_sva_negative_tb;

    logic clk = 0;
    logic rst_n = 0;

    logic [7:0] rx_data = 0;

    logic rx_valid = 0;
    logic rx_ready = 1;
    logic rx_busy = 0;

    logic framing_error = 0;
    logic overrun_error = 0;
    logic false_start = 0;

    uart_rx_assertions checker_inst (
        .clk(clk),
        .rst_n(rst_n),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_ready(rx_ready),
        .rx_busy(rx_busy),
        .framing_error(framing_error),
        .overrun_error(overrun_error),
        .false_start(false_start)
    );

    always #5 clk = ~clk;

    task automatic baseline;

        @(negedge clk);

        rst_n = 1;
        rx_data = 0;
        rx_valid = 0;
        rx_ready = 1;
        rx_busy = 0;

        framing_error = 0;
        overrun_error = 0;
        false_start = 0;

        repeat (3) @(negedge clk);

    endtask

    initial begin

        $display("======================================");
        $display("RX ASSERTION NEGATIVE TESTING");
        $display("INTENTIONAL ASSERTION ERRORS EXPECTED");
        $display("======================================");

        repeat (3) @(negedge clk);

        baseline();

        // A01: Corrupt stalled data

        $display("INJECT A01");

        rx_valid = 1;
        rx_ready = 0;
        rx_data = 8'hAA;

        @(negedge clk);

        rx_data = 8'h55;
        rx_ready = 1;

        @(negedge clk);

        baseline();

        // A02: Drop valid during stall

        $display("INJECT A02");

        rx_valid = 1;
        rx_ready = 0;

        @(negedge clk);

        rx_valid = 0;
        rx_ready = 1;

        @(negedge clk);

        baseline();

        // A03: Extended framing error

        $display("INJECT A03");

        framing_error = 1;

        repeat (2) @(negedge clk);

        framing_error = 0;

        baseline();

        // A04: Extended overrun error

        $display("INJECT A04");

        overrun_error = 1;

        repeat (2) @(negedge clk);

        overrun_error = 0;

        baseline();

        // A05: Extended false start

        $display("INJECT A05");

        false_start = 1;

        repeat (2) @(negedge clk);

        false_start = 0;

        baseline();

        // A06: Simultaneous error events

        $display("INJECT A06");

        framing_error = 1;
        overrun_error = 1;

        @(negedge clk);

        framing_error = 0;
        overrun_error = 0;

        baseline();

        // A07: Incorrect synchronous reset

        $display("INJECT A07");

        rst_n = 0;
        rx_data = 8'hAA;

        @(negedge clk);

        rst_n = 1;

        @(negedge clk);

        rx_data = 0;

        baseline();

        // A08: Unknown output

        $display("INJECT A08");

        rx_data = 8'hXX;

        @(negedge clk);

        rx_data = 0;

        baseline();

        $display("======================================");
        $display("ALL 8 NEGATIVE STIMULI EXECUTED");
        $display("CHECK ASSERTION FAILURE LOG");
        $display("======================================");

        $finish;

    end

    initial begin
        #10000;
        $fatal(1, "NEGATIVE TEST TIMEOUT");
    end

endmodule
