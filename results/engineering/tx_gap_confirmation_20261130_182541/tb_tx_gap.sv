`timescale 1ns/1ps

module tb_tx_gap;

    logic clk = 0;
    always #5 clk = ~clk;

    logic rst_n = 0;
    logic baud_tick = 0;

    logic tx_valid = 0;
    logic [7:0] tx_data = 8'h00;

    logic [1:0] parity_mode = 0;
    logic two_stop_bits = 0;

    wire tx_ready;
    wire tx_serial;
    wire tx_busy;
    wire tx_done;

    integer divider = 0;

    localparam integer BIT_NS = 1000;

    integer configs = 0;
    integer checked = 0;
    integer extra_gap = 0;
    integer gapless = 0;
    integer unexpected = 0;

    uart_tx_configurable dut (
        .clk(clk),
        .rst_n(rst_n),
        .baud_tick(baud_tick),
        .tx_valid(tx_valid),
        .tx_data(tx_data),
        .parity_mode(parity_mode),
        .two_stop_bits(two_stop_bits),
        .tx_ready(tx_ready),
        .tx_serial(tx_serial),
        .tx_busy(tx_busy),
        .tx_done(tx_done)
    );

    // 100 MHz clock.
    // One baud tick every 100 clock cycles.
    // Equivalent diagnostic baud = 1 Mbps.

    always @(posedge clk) begin

        if (!rst_n) begin

            divider <= 0;
            baud_tick <= 0;

        end else begin

            baud_tick <= 0;

            if (divider == 99) begin

                divider <= 0;
                baud_tick <= 1;

            end else begin

                divider <= divider + 1;

            end

        end

    end

    task automatic run_format(
        input logic [1:0] parity,
        input logic stops,
        input string name
    );

        time last_start;
        time next_start;
        time interval_ns;

        integer expected_bits;
        integer k;

        begin

            @(negedge clk);

            rst_n = 0;
            tx_valid = 0;

            parity_mode = parity;
            two_stop_bits = stops;

            repeat (10) @(negedge clk);

            rst_n = 1;

            repeat (5) @(negedge clk);

            expected_bits =
                10 +
                ((parity != 0) ? 1 : 0) +
                (stops ? 1 : 0);

            configs++;

            $display("");
            $display("==============================");
            $display("FORMAT=%s",name);
            $display("EXPECTED_BITS=%0d",expected_bits);
            $display("==============================");

            // Keep source data continuously available.
            // For 0x00, each falling edge corresponds
            // to a new start bit in all tested formats.

            tx_valid = 1;
            tx_data = 8'h00;

            @(negedge tx_serial);

            last_start = $time;

            for (k=0; k<8; k++) begin

                @(negedge tx_serial);

                next_start = $time;

                interval_ns =
                    next_start - last_start;

                checked++;

                $display(
                    "INTERVAL=%0d ACTUAL_NS=%0d IDEAL_NS=%0d",
                    k+1,
                    interval_ns,
                    expected_bits * BIT_NS
                );

                if (
                    interval_ns ==
                    (expected_bits+1)*BIT_NS
                ) begin

                    extra_gap++;

                    $display("EXTRA_IDLE_BIT=YES");

                end else if (
                    interval_ns ==
                    expected_bits*BIT_NS
                ) begin

                    gapless++;

                    $display("GAPLESS=PASS");

                end else begin

                    unexpected++;

                    $display("UNEXPECTED_INTERVAL");

                end

                last_start = next_start;

            end

            @(negedge clk);

            tx_valid = 0;

            wait (!tx_busy);

            repeat (10) @(negedge clk);

        end

    endtask

    initial begin

        $display("UART TX GAP DIAGNOSTIC");
        $display("CLOCK=100MHz");
        $display("DIAGNOSTIC_BAUD=1000000");

        run_format(2'b00,0,"8N1");
        run_format(2'b00,1,"8N2");

        run_format(2'b01,0,"8E1");
        run_format(2'b01,1,"8E2");

        run_format(2'b10,0,"8O1");
        run_format(2'b10,1,"8O2");

        $display("");
        $display("==============================");
        $display("TX GAP DIAGNOSTIC SUMMARY");
        $display("==============================");

        $display("CONFIGURATIONS=%0d/6",configs);
        $display("INTERVALS_CHECKED=%0d/48",checked);
        $display("EXTRA_GAP_INTERVALS=%0d",extra_gap);
        $display("GAPLESS_INTERVALS=%0d",gapless);
        $display("UNEXPECTED_INTERVALS=%0d",unexpected);

        if (
            configs == 6 &&
            checked == 48 &&
            extra_gap == 48 &&
            unexpected == 0
        ) begin

            $display("TX_EXTRA_GAP_BUG=CONFIRMED");

        end else if (
            configs == 6 &&
            checked == 48 &&
            gapless == 48 &&
            unexpected == 0
        ) begin

            $display("TX_EXTRA_GAP_BUG=NOT_REPRODUCED");

        end else begin

            $display("TX_EXTRA_GAP_BUG=REVIEW_REQUIRED");

        end

        $display("==============================");

        $finish;

    end

    initial begin

        #10000000;

        $fatal(1,"DIAGNOSTIC WATCHDOG TIMEOUT");

    end

endmodule
