`timescale 1ns / 1ps

module uart_rx_configurable_toggle_tb;

    localparam realtime BIT_NS = 1.0e9 / 115200.0;

    logic clk = 0;
    logic rst_n = 0;

    logic baud_tick, os_tick;

    logic rx_serial = 1;
    logic [1:0] parity_mode = 0;
    logic two_stop_bits = 0;

    logic [7:0] rx_data;
    logic rx_valid;
    logic rx_ready = 1;
    logic rx_busy;

    logic parity_error;
    logic framing_error;
    logic overrun_error;
    logic false_start;

    int received_count = 0;
    int parity_count = 0;
    int unexpected_errors = 0;
    int passed_cases = 0;

    logic [7:0] last_received;

    always #5 clk = ~clk;

    uart_baud_gen #(
        .CLK_FREQ_HZ(100_000_000),
        .BAUD_RATE(115_200),
        .OVERSAMPLE(16)
    ) baud_gen (
        .clk(clk),
        .rst_n(rst_n),
        .baud_tick(baud_tick),
        .os_tick(os_tick)
    );

    uart_rx_configurable dut (
        .clk(clk),
        .rst_n(rst_n),
        .os_tick(os_tick),
        .rx_serial(rx_serial),
        .parity_mode(parity_mode),
        .two_stop_bits(two_stop_bits),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_ready(rx_ready),
        .rx_busy(rx_busy),
        .parity_error(parity_error),
        .framing_error(framing_error),
        .overrun_error(overrun_error),
        .false_start(false_start)
    );

    // Monitor natural internal signal transitions.

    wire [24:0] observed = {
        dut.rx_meta,
        dut.rx_sync,
        dut.sample_count,
        dut.vote_count,
        dut.bit_index,
        dut.shift_reg,
        dut.parity_reg,
        dut.stop_reg,
        dut.parity_bad,
        dut.majority_bit,
        dut.expected_parity
    };

    logic [24:0] previous;

    bit [24:0] rise_mask = '0;
    bit [24:0] fall_mask = '0;

    bit monitor_started = 0;

    always @(negedge clk) begin

        if (!rst_n) begin

            monitor_started = 0;

        end
        else begin

            if ($isunknown(observed))
                $fatal(1, "Unknown internal RX signal");

            if (monitor_started) begin

                rise_mask |= ~previous & observed;
                fall_mask |= previous & ~observed;

            end

            previous = observed;
            monitor_started = 1;

        end

    end

    // Independent receive scoreboard.

    always @(posedge clk) begin

        if (rst_n) begin

            if (rx_valid && rx_ready) begin

                received_count++;
                last_received = rx_data;

            end

            if (parity_error)
                parity_count++;

            if (framing_error ||
                overrun_error ||
                false_start)
                unexpected_errors++;

        end

    end

    function automatic bit model_parity(
        input logic [7:0] value,
        input logic [1:0] mode
    );

        int ones;

        ones = 0;

        for (int i = 0; i < 8; i++)
            if (value[i])
                ones++;

        if (mode == 2'b10)
            return !(ones % 2);

        return (ones % 2);

    endfunction

    task automatic drive_and_check(
        input logic [7:0] value,
        input logic [1:0] mode,
        input bit stops,
        input bit corrupt_parity
    );

        int old_received;
        int old_parity;
        int old_errors;

        old_received = received_count;
        old_parity = parity_count;
        old_errors = unexpected_errors;

        @(negedge clk);

        parity_mode = mode;
        two_stop_bits = stops;

        rx_serial = 0;

        #(BIT_NS);

        for (int i = 0; i < 8; i++) begin

            rx_serial = value[i];

            #(BIT_NS);

        end

        if (mode == 2'b01 ||
            mode == 2'b10) begin

            rx_serial =
                model_parity(value, mode) ^
                corrupt_parity;

            #(BIT_NS);

        end

        rx_serial = 1;

        #(BIT_NS);

        if (stops)
            #(BIT_NS);

        #(BIT_NS);

        if (corrupt_parity) begin

            if (received_count != old_received ||
                parity_count != old_parity + 1)

                $fatal(1,
                    "Parity rejection failed");

        end
        else begin

            if (received_count != old_received + 1 ||
                last_received !== value ||
                parity_count != old_parity)

                $fatal(1,
                    "Valid frame reception failed");

        end

        if (unexpected_errors != old_errors ||
            rx_busy !== 1'b0 ||
            rx_valid !== 1'b0)

            $fatal(1, "Unexpected RX behavior");

        passed_cases++;

        $display(
            "CASE PASS: DATA=%02h MODE=%0d STOPS=%0d CORRUPT=%0d",
            value, mode, stops+1, corrupt_parity
        );

    endtask

    initial begin

        $display("====================================");
        $display("CONFIGURABLE RX TOGGLE AUDIT");
        $display("====================================");

        repeat (5) @(negedge clk);
        #1;

        rst_n = 1;

        // Natural register and logic transitions.

        drive_and_check(8'h00, 2'b00, 0, 0);
        drive_and_check(8'hFF, 2'b01, 1, 0);
        drive_and_check(8'h01, 2'b10, 0, 0);
        drive_and_check(8'h00, 2'b10, 1, 0);
        drive_and_check(8'hAA, 2'b01, 0, 1);
        drive_and_check(8'h55, 2'b10, 1, 1);
        drive_and_check(8'hFF, 2'b00, 0, 0);
        drive_and_check(8'h00, 2'b01, 0, 0);

        repeat (5) @(negedge clk);
        #1;

        $display("====================================");
        $display("RX INDEPENDENT TOGGLE AUDIT SUMMARY");
        $display("====================================");

        $display("Passed cases: %0d / 8",
                 passed_cases);

        $display("Valid received frames: %0d / 6",
                 received_count);

        $display("Expected parity errors: %0d / 2",
                 parity_count);

        $display("Unexpected errors: %0d",
                 unexpected_errors);

        $display("Rising mask : %07h", rise_mask);
        $display("Falling mask: %07h", fall_mask);

        $display("RX META RISE/FALL: %b / %b",
                 rise_mask[24], fall_mask[24]);

        $display("RX SYNC RISE/FALL: %b / %b",
                 rise_mask[23], fall_mask[23]);

        $display("SAMPLE COUNT RISE/FALL: %h / %h",
                 rise_mask[22:19], fall_mask[22:19]);

        $display("VOTE COUNT RISE/FALL: %h / %h",
                 rise_mask[18:17], fall_mask[18:17]);

        $display("BIT INDEX RISE/FALL: %h / %h",
                 rise_mask[16:14], fall_mask[16:14]);

        $display("SHIFT REGISTER RISE/FALL: %02h / %02h",
                 rise_mask[13:6], fall_mask[13:6]);

        $display("PARITY MODE RISE/FALL: %h / %h",
                 rise_mask[5:4], fall_mask[5:4]);

        $display("STOP REG RISE/FALL: %b / %b",
                 rise_mask[3], fall_mask[3]);

        $display("PARITY BAD RISE/FALL: %b / %b",
                 rise_mask[2], fall_mask[2]);

        $display("MAJORITY BIT RISE/FALL: %b / %b",
                 rise_mask[1], fall_mask[1]);

        $display("EXPECTED PARITY RISE/FALL: %b / %b",
                 rise_mask[0], fall_mask[0]);

        $display("Rising transitions: %0d / 25",
                 $countones(rise_mask));

        $display("Falling transitions: %0d / 25",
                 $countones(fall_mask));

        $display("Total transitions: %0d / 50",
                 $countones(rise_mask) +
                 $countones(fall_mask));

        if (passed_cases == 8 &&
            received_count == 6 &&
            parity_count == 2 &&
            unexpected_errors == 0 &&
            rise_mask === 25'h1FFFFFF &&
            fall_mask === 25'h1FFFFFF)

            $display("CONFIGURABLE RX TOGGLE AUDIT: PASS");

        else

            $fatal(1,
                "CONFIGURABLE RX TOGGLE AUDIT: FAIL");

        $finish;

    end

    initial begin

        #2_000_000;

        $fatal(1, "RX TOGGLE AUDIT TIMEOUT");

    end

endmodule
