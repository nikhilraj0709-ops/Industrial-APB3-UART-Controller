`timescale 1ns/1ps

module tb_continuous_ab;

    localparam integer N = 1024;
    localparam integer BIT_NS = 1000;

    logic clk = 0;
    always #5 clk = ~clk;

    logic [0:0] btn = 1;
    logic [4:0] sw = 5'b00011;

    logic serial_in = 1;

    wire serial_out;
    wire [3:0] led;

    wire [3:0] D0_AN, D1_AN;
    wire [7:0] D0_SEG, D1_SEG;

    integer sent = 0;
    integer received = 0;
    integer mismatches = 0;
    integer stop_errors = 0;
    integer overruns = 0;
    integer other_errors = 0;

    integer tx_fifo_peak = 0;
    integer rx_fifo_peak = 0;

    logic [7:0] expected [0:N-1];

    bit completed = 0;

    uart_boolean_demo dut (

        .clk(clk),
        .btn(btn),
        .sw(sw),

        .UART_rxd(serial_in),
        .UART_txd(serial_out),

        .led(led),

        .D0_AN(D0_AN),
        .D0_SEG(D0_SEG),

        .D1_AN(D1_AN),
        .D1_SEG(D1_SEG)

    );

    // Internal event and occupancy observation.

    always @(posedge clk) begin

        if (!btn[0] && led[0]) begin

            if (dut.dut.overrun_error)
                overruns++;

            if (
                dut.dut.parity_error ||
                dut.dut.framing_error ||
                dut.dut.false_start ||
                dut.dut.fifo_internal_error
            )
                other_errors++;

            if (
                dut.dut.tx_fifo_count >
                tx_fifo_peak
            )
                tx_fifo_peak =
                    dut.dut.tx_fifo_count;

            if (
                dut.dut.rx_fifo_count >
                rx_fifo_peak
            )
                rx_fifo_peak =
                    dut.dut.rx_fifo_count;

        end

    end

    // Independent UART stimulus.
    // No per-byte waiting or inter-frame idle gap.

    task automatic send_byte(
        input logic [7:0] value
    );

        integer b;

        begin

            serial_in = 0;
            #(BIT_NS);

            for (b=0; b<8; b++) begin

                serial_in = value[b];
                #(BIT_NS);

            end

            serial_in = 1;
            #(BIT_NS);

            sent++;

        end

    endtask

    // Independent receiver.
    // Samples the serial wire at bit centers.

    initial begin : serial_monitor

        logic [7:0] value;
        integer b;

        forever begin

            @(negedge serial_out);

            #(BIT_NS/2);

            if (serial_out !== 1'b0) begin

                stop_errors++;

            end else begin

                for (b=0; b<8; b++) begin

                    #(BIT_NS);

                    value[b] = serial_out;

                end

                #(BIT_NS);

                if (serial_out !== 1'b1)
                    stop_errors++;

                if (received >= N) begin

                    mismatches++;

                end else if (
                    value !== expected[received]
                ) begin

                    mismatches++;

                end

                received++;

            end

        end

    end

    initial begin : main_test

        integer k;
        logic [31:0] prng;

        prng = 32'h261130A5;

        for (k=0; k<N; k++) begin

            prng = prng ^
                   (prng << 13);

            prng = prng ^
                   (prng >> 17);

            prng = prng ^
                   (prng << 5);

            expected[k] = prng[7:0];

        end

        $display("BOARD CONTINUOUS A/B TEST");
        $display("BAUD=1000000");
        $display("FORMAT=8N1");
        $display("FIFO_DEPTH=16");
        $display("TARGET_BYTES=%0d",N);

        repeat (20) @(negedge clk);

        btn = 0;

        wait (led[0] === 1'b1);

        repeat (200) @(negedge clk);

        if (led[2] !== 1'b0)
            $fatal(1,"INITIALIZATION ERROR");

        for (k=0; k<N; k++) begin

            send_byte(expected[k]);

        end

        // Allow all queued frames to drain.
        // This does not insert gaps into input traffic.

        #(BIT_NS*1000);

        $display("");
        $display("================================");
        $display("CONTINUOUS A/B SUMMARY");
        $display("================================");

        $display("TX_BYTES=%0d",sent);
        $display("RX_BYTES=%0d",received);
        $display("MISSING_BYTES=%0d",sent-received);

        $display(
            "POSITIONAL_MISMATCHES=%0d",
            mismatches
        );

        $display("RX_OVERRUN_EVENTS=%0d",overruns);
        $display("OTHER_ERROR_EVENTS=%0d",other_errors);
        $display("MONITOR_STOP_ERRORS=%0d",stop_errors);

        $display("TX_FIFO_PEAK=%0d",tx_fifo_peak);
        $display("RX_FIFO_PEAK=%0d",rx_fifo_peak);

        $display("BOARD_FAULT_LED=%0d",led[2]);

        if (
            sent == N &&
            received == N &&
            mismatches == 0 &&
            overruns == 0 &&
            other_errors == 0 &&
            stop_errors == 0 &&
            led[2] == 0
        ) begin

            $display("CONTINUOUS_AB_STATUS=PASS");

        end else begin

            $display("CONTINUOUS_AB_STATUS=FAIL");

        end

        $display("================================");

        completed = 1;

        $finish;

    end

    initial begin

        #20000000;

        if (!completed)
            $fatal(1,"WATCHDOG TIMEOUT");

    end

endmodule
