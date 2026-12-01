`timescale 1ns / 1ps

module uart_rx_configurable_tb;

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

    initial begin

        $display("====================================");
        $display("CONFIGURABLE UART RX VERIFICATION");
        $display("====================================");

        repeat (5) @(negedge clk);

        rst_n = 1;

        // Phase 1: exhaustive data and configuration

        for (int p = 0; p < 3; p++) begin

            for (int s = 0; s < 2; s++) begin

                for (int d = 0; d < 256; d++) begin

                    verify_good(
                        8'(d), 2'(p), 1'(s),
                        BIT_NS, 1'(d % 2)
                    );

                    cross_mask[(p*2+s)*256+d] = 1;

                    frame_cov.sample(
                        8'(d), 2'(p), 1'(s)
                    );

                    exhaustive_passed++;

                end

                $display(
                    "FORMAT PASS: PARITY=%0d STOPS=%0d BYTES=256",
                    p, s+1
                );

            end

        end

        // Phase 2: baud mismatch cross verification

        $display("PHASE 2: BAUD MISMATCH");

        for (int p = 0; p < 3; p++) begin

            for (int s = 0; s < 2; s++) begin

                for (int m = -3; m <= 3; m++) begin

                    for (int d = 0; d < 6; d++) begin

                        verify_good(
                            pattern(d),
                            2'(p), 1'(s),
                            BIT_NS/(1.0+m/100.0),
                            0
                        );

                        mismatch_mask[
                            ((p*2+s)*7+(m+3))*6+d
                        ] = 1;

                        mismatch_cov.sample(
                            pattern(d),
                            2'(p), 1'(s), m
                        );

                        mismatch_passed++;

                    end

                end

            end

        end

        $display("BAUD MISMATCH CASES: %0d / 252",
                 mismatch_passed);

        // Phase 3: reserved configuration

        verify_good(
            8'hA5, 2'b11, 0,
            BIT_NS, 0
        );

        reserved_passed++;

        verify_good(
            8'h5A, 2'b11, 1,
            BIT_NS, 0
        );

        reserved_passed++;

        // Phase 4: parity error rejection

        for (int p = 1; p <= 2; p++)
            for (int s = 0; s < 2; s++)
                verify_bad(
                    2'(p), 1'(s),
                    3'b001, 0
                );

        // Phase 5: first and second stop-bit errors

        for (int p = 0; p < 3; p++) begin

            verify_bad(2'(p), 0, 3'b010, 1);
            verify_bad(2'(p), 1, 3'b010, 1);
            verify_bad(2'(p), 1, 3'b100, 1);

        end

        // Phase 6: simultaneous parity/framing fault

        verify_bad(2'b01, 0, 3'b011, 1);
        verify_bad(2'b10, 1, 3'b101, 1);

        // Phase 7: receiver protection and recovery

        test_overrun(0);
        test_overrun(1);

        test_false_start();
        test_break();
        test_reset();
        test_illegal_state();

        // Final evidence

        $display("====================================");
        $display("CONFIGURABLE RX FINAL SUMMARY");
        $display("====================================");

        $display("Total passed checks: %0d", passed);

        $display("Exhaustive cases: %0d / 1536",
                 exhaustive_passed);

        $display("Data/config cross bins: %0d / 1536",
                 $countones(cross_mask));

        $display("Baud mismatch cases: %0d / 252",
                 mismatch_passed);

        $display("Baud cross bins: %0d / 252",
                 $countones(mismatch_mask));

        $display("Configuration changes: %0d / 768",
                 config_passed);

        $display("Reserved cases: %0d / 2",
                 reserved_passed);

        $display("Parity errors: %0d", parity_count);
        $display("Framing errors: %0d", framing_count);
        $display("Overrun errors: %0d", overrun_count);
        $display("False starts: %0d", false_count);

        $display("Frame coverage: %0.2f%%",
                 frame_cov.get_inst_coverage());

        $display("Baud coverage: %0.2f%%",
                 mismatch_cov.get_inst_coverage());

        if (passed == 1814 &&
            exhaustive_passed == 1536 &&
            mismatch_passed == 252 &&
            config_passed == 768 &&
            reserved_passed == 2 &&
            $countones(cross_mask) == 1536 &&
            $countones(mismatch_mask) == 252 &&
            parity_count == 4 &&
            framing_count == 12 &&
            overrun_count == 2 &&
            false_count == 1)

            $display("CONFIGURABLE UART RX: PASS");

        else

            $fatal(1, "CONFIGURABLE UART RX: FAIL");

        $finish;

    end

    initial begin

        #300_000_000;

        $fatal(1, "CONFIGURABLE RX TIMEOUT");

    end

endmodule
