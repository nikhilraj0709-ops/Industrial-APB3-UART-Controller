`timescale 1ns / 1ps

module uart_rx_configurable_advanced_tb;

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

    int passed = 0;
    int exhaustive_passed = 0;
    int mismatch_passed = 0;
    int config_passed = 0;
    int reserved_passed = 0;

    int received_count = 0;

    int parity_count = 0;
    int framing_count = 0;
    int overrun_count = 0;
    int false_count = 0;

    logic [7:0] received [0:4095];

    bit [1535:0] cross_mask = '0;
    bit [251:0] mismatch_mask = '0;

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

    // Independent receive monitor

    always @(posedge clk) begin

        if (rst_n) begin

            if (rx_valid && rx_ready) begin

                if (received_count >= 4096)
                    $fatal(1, "Scoreboard overflow");

                received[received_count] = rx_data;
                received_count++;

            end

            if (parity_error)
                parity_count++;

            if (framing_error)
                framing_count++;

            if (overrun_error)
                overrun_count++;

            if (false_start)
                false_count++;

        end

    end

    // Exhaustive data/configuration coverage

    covergroup cg_frame with function sample(
        logic [7:0] value,
        logic [1:0] mode,
        bit stops
    );

        option.per_instance = 1;

        cp_data: coverpoint value {
            bins all_bytes[] = {[0:255]};
        }

        cp_parity: coverpoint mode {
            bins none = {0};
            bins even = {1};
            bins odd  = {2};
        }

        cp_stop: coverpoint stops {
            bins one_stop = {0};
            bins two_stop = {1};
        }

        frame_cross:
            cross cp_data, cp_parity, cp_stop;

    endgroup

    cg_frame frame_cov = new();

    // Independent baud mismatch coverage

    covergroup cg_mismatch with function sample(
        logic [7:0] value,
        logic [1:0] mode,
        bit stops,
        int mismatch
    );

        option.per_instance = 1;

        cp_data: coverpoint value {
            bins patterns[] = {
                8'h00, 8'hFF, 8'h55,
                8'hAA, 8'hA5, 8'h5A
            };
        }

        cp_parity: coverpoint mode {
            bins modes[] = {[0:2]};
        }

        cp_stop: coverpoint stops {
            bins stops[] = {[0:1]};
        }

        cp_mismatch: coverpoint mismatch {
            bins offsets[] = {[-3:3]};
        }

        baud_cross:
            cross cp_data, cp_parity,
                  cp_stop, cp_mismatch;

    endgroup

    cg_mismatch mismatch_cov = new();

    // Protocol assertions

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

    function automatic int error_total();

        return parity_count + framing_count +
               overrun_count + false_count;

    endfunction

    // Independent parity reference model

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

    // Independent asynchronous serial driver
    //
    // fault[0]: corrupt parity
    // fault[1]: corrupt first stop bit
    // fault[2]: corrupt second stop bit

    task automatic drive_frame(
        input logic [7:0] value,
        input logic [1:0] mode,
        input bit stops,
        input realtime period_ns,
        input bit [2:0] fault,
        input bit change_config
    );

        @(negedge clk);

        parity_mode = mode;
        two_stop_bits = stops;

        rx_serial = 0;

        #(period_ns);

        if (change_config) begin

            parity_mode =
                (mode == 2'b01) ?
                2'b10 : 2'b01;

            two_stop_bits = !stops;

        end

        for (int i = 0; i < 8; i++) begin

            rx_serial = value[i];

            #(period_ns);

        end

        if (mode == 2'b01 ||
            mode == 2'b10) begin

            rx_serial =
                model_parity(value, mode) ^ fault[0];

            #(period_ns);

        end

        rx_serial = !fault[1];

        #(period_ns);

        if (stops) begin

            rx_serial = !fault[2];

            #(period_ns);

        end

        rx_serial = 1;

    endtask

    // Successful reception scoreboard

    task automatic verify_good(
        input logic [7:0] value,
        input logic [1:0] mode,
        input bit stops,
        input realtime period_ns,
        input bit change_config
    );

        int old_received;
        int old_errors;

        old_received = received_count;
        old_errors = error_total();

        drive_frame(
            value, mode, stops,
            period_ns, 3'b000,
            change_config
        );

        #(BIT_NS);

        if (received_count != old_received + 1 ||
            received[old_received] !== value ||
            error_total() != old_errors ||
            rx_valid !== 1'b0 ||
            rx_busy !== 1'b0)

            $fatal(1,
                "RX DATA FAIL: data=%02h mode=%0d stops=%0d count=%0d errors=%0d",
                value, mode, stops+1,
                received_count-old_received,
                error_total()-old_errors);

        passed++;

        if (change_config)
            config_passed++;

    endtask

    // Corrupted frame must not reach the scoreboard.

    task automatic verify_bad(
        input logic [1:0] mode,
        input bit stops,
        input bit [2:0] fault,
        input bit expect_framing
    );

        int old_received;
        int old_parity;
        int old_framing;
        int old_overrun;
        int old_false;

        old_received = received_count;
        old_parity = parity_count;
        old_framing = framing_count;
        old_overrun = overrun_count;
        old_false = false_count;

        drive_frame(
            8'hA5, mode, stops,
            BIT_NS, fault, 0
        );

        #(BIT_NS * 2.0);

        if (received_count != old_received ||
            rx_valid !== 1'b0 ||
            rx_busy !== 1'b0 ||
            parity_count != old_parity +
                            int'(!expect_framing) ||
            framing_count != old_framing +
                             int'(expect_framing) ||
            overrun_count != old_overrun ||
            false_count != old_false)

            $fatal(1,
                "CORRUPTED FRAME REJECTION FAILED: fault=%b",
                fault);

        passed++;

        $display(
            "ERROR REJECTION PASS: mode=%0d stops=%0d fault=%b",
            mode, stops+1, fault
        );

    endtask

    // Test data protection under backpressure.

    task automatic test_overrun(input bit stops);

        int old_received;
        int old_errors;
        int old_overrun;

        old_received = received_count;
        old_errors = error_total();
        old_overrun = overrun_count;

        @(negedge clk);
        rx_ready = 0;

        drive_frame(
            8'hA5, 2'b01, stops,
            BIT_NS, 0, 0
        );

        #(BIT_NS);

        if (rx_valid !== 1'b1 ||
            rx_data !== 8'hA5)
            $fatal(1, "Overrun precondition failed");

        drive_frame(
            8'h5A, 2'b10, stops,
            BIT_NS, 0, 0
        );

        #(BIT_NS);

        if (rx_valid !== 1'b1 ||
            rx_data !== 8'hA5 ||
            received_count != old_received ||
            overrun_count != old_overrun + 1 ||
            error_total() != old_errors + 1)

            $fatal(1, "Overrun protection failed");

        @(negedge clk);
        rx_ready = 1;

        repeat (5) @(negedge clk);
        #1;

        if (received_count != old_received + 1 ||
            received[old_received] !== 8'hA5 ||
            rx_valid !== 1'b0)

            $fatal(1, "Overrun recovery failed");

        passed++;

        $display("OVERRUN PASS: STOPS=%0d",
                 stops+1);

    endtask

    task automatic test_false_start;

        int old_errors;
        int old_false;
        int old_received;

        old_errors = error_total();
        old_false = false_count;
        old_received = received_count;

        @(negedge clk);

        rx_serial = 0;

        #(BIT_NS * 0.25);

        rx_serial = 1;

        #(BIT_NS * 2.0);

        if (false_count != old_false + 1 ||
            error_total() != old_errors + 1 ||
            received_count != old_received ||
            rx_busy !== 1'b0)

            $fatal(1, "False start recovery failed");

        passed++;

        $display("FALSE START: PASS");

    endtask

    task automatic test_break;

        int old_errors;
        int old_framing;
        int old_received;

        old_errors = error_total();
        old_framing = framing_count;
        old_received = received_count;

        @(negedge clk);

        parity_mode = 2'b10;
        two_stop_bits = 1;

        rx_serial = 0;

        #(BIT_NS * 25.0);

        if (rx_busy !== 1'b1 ||
            received_count != old_received ||
            framing_count != old_framing + 1 ||
            error_total() != old_errors + 1)

            $fatal(1, "Break detection failed");

        rx_serial = 1;

        #(BIT_NS * 2.0);

        if (rx_busy !== 1'b0 ||
            rx_valid !== 1'b0 ||
            error_total() != old_errors + 1)

            $fatal(1, "Break recovery failed");

        passed++;

        verify_good(
            8'h96, 2'b10, 1,
            BIT_NS, 0
        );

        $display("BREAK RECOVERY: PASS");

    endtask

    task automatic test_reset;

        @(negedge clk);

        parity_mode = 2'b10;
        two_stop_bits = 1;
        rx_serial = 0;

        #(BIT_NS * 3.0);

        @(negedge clk);

        if (rx_busy !== 1'b1)
            $fatal(1, "Reset precondition failed");

        rst_n = 0;
        rx_serial = 1;

        repeat (5) @(negedge clk);
        #1;

        if (rx_busy !== 1'b0 ||
            rx_valid !== 1'b0 ||
            rx_data !== 8'h00)

            $fatal(1, "RX reset failed");

        @(negedge clk);

        rst_n = 1;

        #(BIT_NS);

        verify_good(
            8'hC3, 2'b01, 1,
            BIT_NS, 0
        );

        passed++;

        $display("MIDFRAME RESET: PASS");

    endtask

    task automatic test_illegal_state;

        int old_errors;
        int old_received;

        old_errors = error_total();
        old_received = received_count;

        @(negedge clk);
        #1;

        force dut.state = 3'b111;

        #1;

        release dut.state;

        #1;

        if (dut.state !== 3'b111)
            $fatal(1, "FSM injection not retained");

        @(posedge clk);
        #1;

        if (dut.state !== 3'b110 ||
            dut.sample_count !== 4'h0 ||
            dut.vote_count !== 2'h0 ||
            dut.bit_index !== 3'h0 ||
            dut.shift_reg !== 8'h00)

            $fatal(1, "FSM recovery failed");

        repeat (5) @(negedge clk);
        #1;

        if (dut.state !== 3'b000 ||
            rx_busy !== 1'b0 ||
            received_count != old_received ||
            error_total() != old_errors)

            $fatal(1, "FSM idle recovery failed");

        verify_good(
            8'hA5, 2'b00, 0,
            BIT_NS, 0
        );

        passed++;

        $display("ILLEGAL FSM RECOVERY: PASS");

    endtask

    function automatic logic [7:0] pattern(
        input int index
    );

        case (index)

            0: return 8'h00;
            1: return 8'hFF;
            2: return 8'h55;
            3: return 8'hAA;
            4: return 8'hA5;
            5: return 8'h5A;

            default: return 8'h00;

        endcase

    endfunction



    int advanced_passed = 0;

    // ------------------------------------------------
    // TEST 1: Back-to-back reception
    // All six configurations
    // ------------------------------------------------

    task automatic test_back_to_back(
        input logic [1:0] mode,
        input bit stops
    );

        int old_received;
        int old_errors;

        old_received = received_count;
        old_errors = error_total();

        drive_frame(
            8'hA5, mode, stops,
            BIT_NS, 0, 0
        );

        drive_frame(
            8'h5A, mode, stops,
            BIT_NS, 0, 0
        );

        drive_frame(
            8'hFF, mode, stops,
            BIT_NS, 0, 0
        );

        drive_frame(
            8'h00, mode, stops,
            BIT_NS, 0, 0
        );

        #(BIT_NS);

        if (received_count != old_received + 4 ||
            received[old_received]   !== 8'hA5 ||
            received[old_received+1] !== 8'h5A ||
            received[old_received+2] !== 8'hFF ||
            received[old_received+3] !== 8'h00 ||
            error_total() != old_errors ||
            rx_valid !== 1'b0 ||
            rx_busy !== 1'b0)

            $fatal(1,
                "BACK-TO-BACK FAILED: MODE=%0d STOPS=%0d",
                mode, stops+1);

        advanced_passed++;

        $display(
            "BACK-TO-BACK PASS: MODE=%0d STOPS=%0d",
            mode, stops+1
        );

    endtask

    // ------------------------------------------------
    // TEST 2: Same-cycle consume and refill
    // ------------------------------------------------

    task automatic test_consume_refill(
        input bit stops
    );

        int old_received;
        int old_errors;

        old_received = received_count;
        old_errors = error_total();

        @(negedge clk);

        rx_ready = 0;

        drive_frame(
            8'hA5, 2'b01, stops,
            BIT_NS, 0, 0
        );

        #(BIT_NS);

        if (rx_valid !== 1'b1 ||
            rx_data !== 8'hA5)

            $fatal(1,
                "CONSUME/REFILL PRECONDITION FAILED");

        fork

            begin

                drive_frame(
                    8'h5A, 2'b01, stops,
                    BIT_NS, 0, 0
                );

            end

            begin

                do begin

                    @(negedge clk);

                end while (
                    dut.state !==
                        (stops ? 3'b101 : 3'b100) ||
                    dut.sample_count !== 4'd9 ||
                    os_tick !== 1'b1
                );

                if (rx_valid !== 1'b1 ||
                    rx_data !== 8'hA5)

                    $fatal(1,
                        "OLD BYTE NOT PRESERVED");

                rx_ready = 1;

                @(posedge clk);
                #1;

                if (rx_valid !== 1'b1 ||
                    rx_data !== 8'h5A)

                    $fatal(1,
                        "SAME-CYCLE REFILL FAILED");

            end

        join

        #(BIT_NS);

        if (received_count != old_received + 2 ||
            received[old_received] !== 8'hA5 ||
            received[old_received+1] !== 8'h5A ||
            error_total() != old_errors ||
            rx_valid !== 1'b0 ||
            rx_busy !== 1'b0)

            $fatal(1,
                "CONSUME/REFILL SCOREBOARD FAILED");

        advanced_passed++;

        $display(
            "SAME-CYCLE CONSUME/REFILL PASS: STOPS=%0d",
            stops+1
        );

    endtask

    // ------------------------------------------------
    // TEST 3: Majority-voting noise rejection
    // ------------------------------------------------

    task automatic test_noise(
        input logic [1:0] mode,
        input bit stops,
        input bit value
    );

        int old_received;
        int old_errors;

        logic [7:0] data_byte;

        old_received = received_count;
        old_errors = error_total();

        data_byte = value ? 8'hFF : 8'h00;

        @(negedge clk);

        parity_mode = mode;
        two_stop_bits = stops;

        // Start bit

        rx_serial = 0;

        #(BIT_NS);

        // First data bit

        rx_serial = value;

        #(BIT_NS * 0.48);

        // Short opposite-polarity disturbance

        rx_serial = !value;

        #(BIT_NS * 0.025);

        rx_serial = value;

        #(BIT_NS * 0.495);

        // Remaining data bits

        for (int i = 1; i < 8; i++) begin

            rx_serial = data_byte[i];

            #(BIT_NS);

        end

        // Correct parity

        if (mode == 2'b01 ||
            mode == 2'b10) begin

            rx_serial = model_parity(
                data_byte, mode
            );

            #(BIT_NS);

        end

        rx_serial = 1;

        #(BIT_NS);

        if (stops)
            #(BIT_NS);

        #(BIT_NS);

        if (received_count != old_received + 1 ||
            received[old_received] !== data_byte ||
            error_total() != old_errors ||
            rx_valid !== 1'b0 ||
            rx_busy !== 1'b0)

            $fatal(1,
                "NOISE REJECTION FAILED");

        advanced_passed++;

        $display(
            "NOISE REJECTION PASS: DATA=%02h MODE=%0d STOPS=%0d",
            data_byte, mode, stops+1
        );

    endtask

    // ------------------------------------------------
    // TEST 4: Reset with unread data
    // ------------------------------------------------

    task automatic test_reset_pending(
        input bit stops
    );

        int old_received;
        int old_errors;

        old_received = received_count;
        old_errors = error_total();

        @(negedge clk);

        rx_ready = 0;

        drive_frame(
            8'hC3, 2'b10, stops,
            BIT_NS, 0, 0
        );

        #(BIT_NS);

        if (rx_valid !== 1'b1 ||
            rx_data !== 8'hC3 ||
            received_count != old_received)

            $fatal(1,
                "PENDING RESET PRECONDITION FAILED");

        @(negedge clk);

        rst_n = 0;

        repeat (5) @(negedge clk);
        #1;

        if (rx_valid !== 1'b0 ||
            rx_busy !== 1'b0 ||
            rx_data !== 8'h00 ||
            parity_error !== 1'b0 ||
            framing_error !== 1'b0 ||
            overrun_error !== 1'b0 ||
            false_start !== 1'b0)

            $fatal(1,
                "RESET DID NOT CLEAR PENDING DATA");

        @(negedge clk);

        rst_n = 1;
        rx_ready = 1;

        #(BIT_NS);

        drive_frame(
            8'h69, 2'b10, stops,
            BIT_NS, 0, 0
        );

        #(BIT_NS);

        if (received_count != old_received + 1 ||
            received[old_received] !== 8'h69 ||
            error_total() != old_errors ||
            rx_valid !== 1'b0 ||
            rx_busy !== 1'b0)

            $fatal(1,
                "POST-RESET RECOVERY FAILED");

        advanced_passed++;

        $display(
            "RESET WITH PENDING DATA PASS: STOPS=%0d",
            stops+1
        );

    endtask

    // ------------------------------------------------
    // Advanced verification sequence
    // ------------------------------------------------

    initial begin

        $display("====================================");
        $display("CONFIGURABLE RX ADVANCED VERIFICATION");
        $display("====================================");

        repeat (5) @(negedge clk);
        #1;

        rst_n = 1;

        // Six back-to-back format tests

        for (int p = 0; p < 3; p++)
            for (int s = 0; s < 2; s++)
                test_back_to_back(
                    2'(p), 1'(s)
                );

        // Two consume/refill tests

        test_consume_refill(0);
        test_consume_refill(1);

        // Twelve noise immunity tests

        for (int p = 0; p < 3; p++)
            for (int s = 0; s < 2; s++) begin

                test_noise(
                    2'(p), 1'(s), 0
                );

                test_noise(
                    2'(p), 1'(s), 1
                );

            end

        // Two pending-data reset tests

        test_reset_pending(0);
        test_reset_pending(1);

        $display("====================================");
        $display("ADVANCED RX FINAL SUMMARY");
        $display("====================================");

        $display(
            "Advanced checks: %0d / 22",
            advanced_passed
        );

        $display(
            "Received frames: %0d / 42",
            received_count
        );

        $display(
            "Unexpected errors: %0d",
            error_total()
        );

        if (advanced_passed == 22 &&
            received_count == 42 &&
            error_total() == 0)

            $display(
                "CONFIGURABLE RX ADVANCED: PASS"
            );

        else

            $fatal(1,
                "CONFIGURABLE RX ADVANCED: FAIL");

        $finish;

    end

    initial begin

        #10_000_000;

        $fatal(1,
            "ADVANCED RX VERIFICATION TIMEOUT");

    end

endmodule
