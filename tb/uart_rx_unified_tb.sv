`timescale 1ns / 1ps

module uart_rx_unified_tb;

    int cross_passed = 0;
    int cross_failed = 0;
    bit [41:0] cross_hit_mask = '0;

    int fault_passed = 0;
    int fault_failed = 0;


    localparam int CLK_FREQ_HZ = 100_000_000;
    localparam int BAUD_RATE = 115_200;

    localparam realtime BIT_NS =
        1.0e9 / BAUD_RATE;

    logic clk = 0;
    logic rst_n = 0;

    logic baud_tick;
    logic os_tick;

    logic rx_serial = 1;
    logic rx_ready = 1;

    logic [7:0] rx_data;
    logic rx_valid;
    logic rx_busy;

    logic framing_error;
    logic overrun_error;
    logic false_start;

    int total_tests = 0;
    int passed_tests = 0;
    int failed_tests = 0;

    int received_count = 0;
    int framing_count = 0;
    int overrun_count = 0;
    int false_start_count = 0;

    logic [7:0] received [0:4095];

    bit [255:0] verified_bytes = '0;

    uart_baud_gen #(
        .CLK_FREQ_HZ(CLK_FREQ_HZ),
        .BAUD_RATE(BAUD_RATE),
        .OVERSAMPLE(16)
    ) baud_gen (
        .clk(clk),
        .rst_n(rst_n),
        .baud_tick(baud_tick),
        .os_tick(os_tick)
    );

    uart_rx dut (
        .clk(clk),
        .rst_n(rst_n),
        .os_tick(os_tick),
        .rx_serial(rx_serial),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_ready(rx_ready),
        .rx_busy(rx_busy),
        .framing_error(framing_error),
        .overrun_error(overrun_error),
        .false_start(false_start)
    );

    always #5 clk = ~clk;

    // Independent output monitor
    always @(posedge clk) begin

        if (rst_n) begin

            if (rx_valid && rx_ready) begin

                if (received_count >= 4096)
                    $fatal(1, "Monitor buffer overflow");

                received[received_count] = rx_data;
                received_count++;

            end

            if (framing_error)
                framing_count++;

            if (overrun_error)
                overrun_count++;

            if (false_start)
                false_start_count++;

        end

    end

    task automatic check_result(
        input bit condition,
        input string test_name
    );

        total_tests++;

        if (condition) begin
            passed_tests++;
        end
        else begin
            failed_tests++;
            $error("FAIL: %s", test_name);
        end

    endtask

    // Independent asynchronous serial driver
    task automatic drive_frame(
        input logic [7:0] value,
        input realtime bit_period,
        input bit bad_stop
    );

        rx_serial = 0;
        #(bit_period);

        for (int i = 0; i < 8; i++) begin

            rx_serial = value[i];
            #(bit_period);

        end

        rx_serial = !bad_stop;
        #(bit_period);

        rx_serial = 1;

    endtask

    task automatic send_and_check(
        input logic [7:0] value,
        input realtime bit_period
    );

        int count_before;
        int frame_before;
        int overrun_before;
        int false_before;
        bit correct;

        count_before = received_count;
        frame_before = framing_count;
        overrun_before = overrun_count;
        false_before = false_start_count;

        #37;

        drive_frame(value, bit_period, 0);

        repeat (5) @(negedge clk);
        #1;

        correct =
            (received_count == count_before + 1) &&
            (received[count_before] === value) &&
            (framing_count == frame_before) &&
            (overrun_count == overrun_before) &&
            (false_start_count == false_before);

        check_result(
            correct,
            $sformatf("RX byte %02h", value)
        );

        if (correct)
            verified_bytes[value] = 1;

    endtask

    task automatic test_back_to_back;

        int count_before;
        int errors_before;

        count_before = received_count;

        errors_before =
            framing_count + overrun_count +
            false_start_count;

        drive_frame(8'hA5, BIT_NS, 0);
        drive_frame(8'h5A, BIT_NS, 0);

        repeat (5) @(negedge clk);
        #1;

        check_result(
            received_count == count_before + 2 &&
            received[count_before] === 8'hA5 &&
            received[count_before+1] === 8'h5A &&
            framing_count + overrun_count +
            false_start_count == errors_before,
            "BACK_TO_BACK"
        );

    endtask

    task automatic test_false_start;

        int count_before;
        int false_before;
        int frame_before;
        int overrun_before;

        count_before = received_count;
        false_before = false_start_count;
        frame_before = framing_count;
        overrun_before = overrun_count;

        rx_serial = 0;
        #(BIT_NS / 4.0);

        rx_serial = 1;
        #(BIT_NS * 2.0);

        check_result(
            received_count == count_before &&
            false_start_count == false_before + 1 &&
            framing_count == frame_before &&
            overrun_count == overrun_before &&
            rx_busy === 1'b0,
            "FALSE_START_REJECTION"
        );

    endtask

    task automatic test_framing_error;

        int count_before;
        int frame_before;
        int false_before;
        int overrun_before;

        count_before = received_count;
        frame_before = framing_count;
        false_before = false_start_count;
        overrun_before = overrun_count;

        drive_frame(8'h55, BIT_NS, 1);

        #(BIT_NS);

        check_result(
            received_count == count_before &&
            framing_count == frame_before + 1 &&
            false_start_count == false_before &&
            overrun_count == overrun_before &&
            rx_busy === 1'b0,
            "FRAMING_ERROR_DETECTION"
        );

    endtask

    task automatic test_overrun;

        int count_before;
        int overrun_before;
        int frame_before;
        int false_before;

        count_before = received_count;
        overrun_before = overrun_count;
        frame_before = framing_count;
        false_before = false_start_count;

        @(negedge clk);
        rx_ready = 0;

        drive_frame(8'hA5, BIT_NS, 0);

        check_result(
            rx_valid === 1'b1 &&
            rx_data === 8'hA5 &&
            received_count == count_before,
            "RX_BACKPRESSURE"
        );

        drive_frame(8'h5A, BIT_NS, 0);

        #(BIT_NS);

        check_result(
            overrun_count == overrun_before + 1 &&
            framing_count == frame_before &&
            false_start_count == false_before &&
            rx_data === 8'hA5 &&
            rx_valid === 1'b1 &&
            received_count == count_before,
            "OVERRUN_DATA_PROTECTION"
        );

        @(negedge clk);
        rx_ready = 1;

        repeat (5) @(negedge clk);
        #1;

        check_result(
            received_count == count_before + 1 &&
            received[count_before] === 8'hA5 &&
            rx_valid === 1'b0,
            "READ_AFTER_OVERRUN"
        );

    endtask

    task automatic test_noise;

        int count_before;
        int errors_before;

        count_before = received_count;

        errors_before =
            framing_count + overrun_count +
            false_start_count;

        // Transmit 0xFF with a short glitch in bit 0
        rx_serial = 0;
        #(BIT_NS);

        rx_serial = 1;
        #(BIT_NS * 0.48);

        rx_serial = 0;
        #(BIT_NS * 0.025);

        rx_serial = 1;
        #(BIT_NS * 0.495);

        // Remaining seven data bits and stop bit
        #(BIT_NS * 8.0);

        repeat (5) @(negedge clk);
        #1;

        check_result(
            received_count == count_before + 1 &&
            received[count_before] === 8'hFF &&
            framing_count + overrun_count +
            false_start_count == errors_before,
            "SHORT_GLITCH_TOLERANCE"
        );

    endtask

    task automatic test_reset;

        int count_before;

        count_before = received_count;

        rx_serial = 0;
        #(BIT_NS * 2.5);

        @(negedge clk);
        rst_n = 0;
        rx_serial = 1;

        repeat (5) @(negedge clk);
        #1;

        check_result(
            rx_busy === 1'b0 &&
            rx_valid === 1'b0 &&
            rx_data === 8'h00 &&
            framing_error === 1'b0 &&
            overrun_error === 1'b0 &&
            false_start === 1'b0 &&
            received_count == count_before,
            "MID_FRAME_RESET"
        );

        @(negedge clk);
        rst_n = 1;

        #(BIT_NS);

        send_and_check(8'hA5, BIT_NS);

    endtask

    initial begin

        $display("======================================");
        $display("INDUSTRIAL UART RX VERIFICATION");
        $display("======================================");

        repeat (5) @(negedge clk);
        rst_n = 1;

        #(BIT_NS);

        $display("PHASE 1: DIRECTED TESTS");

        send_and_check(8'h00, BIT_NS);
        send_and_check(8'hFF, BIT_NS);
        send_and_check(8'hA5, BIT_NS);
        send_and_check(8'h5A, BIT_NS);
        send_and_check(8'h55, BIT_NS);
        send_and_check(8'hAA, BIT_NS);

        $display("PHASE 2: EXHAUSTIVE TESTS");

        for (int i = 0; i < 256; i++)
            send_and_check(8'(i), BIT_NS);

        $display("PHASE 3: RANDOM TESTS");

        repeat (1000)
            send_and_check(8'($urandom), BIT_NS);

        $display("PHASE 4: BAUD MISMATCH");

        for (int i = 1; i <= 3; i++) begin

            send_and_check(
                8'h55,
                BIT_NS / (1.0 + i*0.01)
            );

            send_and_check(
                8'hAA,
                BIT_NS / (1.0 - i*0.01)
            );

        end

        $display("PHASE 5: BACK-TO-BACK FRAMES");
        test_back_to_back();

        $display("PHASE 6: FALSE START");
        test_false_start();

        $display("PHASE 7: FRAMING ERROR");
        test_framing_error();

        $display("PHASE 8: OVERRUN PROTECTION");
        test_overrun();

        $display("PHASE 9: NOISE TOLERANCE");
        test_noise();

        $display("PHASE 10: RESET RECOVERY");
        test_reset();

        $display("======================================");
        $display("UART RX VERIFICATION SUMMARY");
        $display("======================================");

        $display("Total tests       : %0d", total_tests);
        $display("Passed tests      : %0d", passed_tests);
        $display("Failed tests      : %0d", failed_tests);

        $display("Verified bytes    : %0d / 256",
                 $countones(verified_bytes));

        $display("Received bytes    : %0d", received_count);
        $display("Framing events    : %0d", framing_count);
        $display("Overrun events    : %0d", overrun_count);
        $display("False start events: %0d", false_start_count);

        if (failed_tests == 0 &&
            passed_tests == total_tests &&
            total_tests == 1277 &&
            $countones(verified_bytes) == 256 &&
            framing_count == 1 &&
            overrun_count == 1 &&
            false_start_count == 1)

            $display("UART RX REGRESSION: PASS");

        else
            $fatal(1, "UART RX REGRESSION: FAIL");

        
        $display("PHASE 11: BAUD AND DATA CROSS COVERAGE");

        for (int mismatch = -3; mismatch <= 3; mismatch++) begin

            verify_cross(8'h00, mismatch);
            verify_cross(8'hFF, mismatch);
            verify_cross(8'h55, mismatch);
            verify_cross(8'hAA, mismatch);
            verify_cross(8'hA5, mismatch);
            verify_cross(8'h5A, mismatch);

        end

        $display("CROSS CASES PASSED: %0d / 42", cross_passed);
        $display("CROSS CASES FAILED: %0d", cross_failed);

        if (cross_passed != 42 || cross_failed != 0)
            $fatal(1, "RX CROSS COVERAGE TEST FAILED");

        $display("RX CROSS COVERAGE TEST: PASS");

        
        $display("PHASE 12: ILLEGAL FSM RECOVERY");

        inject_fault(3'b101);
        send_and_check(8'hA5, BIT_NS);

        inject_fault(3'b110);
        send_and_check(8'hA5, BIT_NS);

        inject_fault(3'b111);
        send_and_check(8'hA5, BIT_NS);

        $display("PHASE 13: EXTENDED CORNER CASES");

        test_consume_refill();
        test_reset_pending();
        test_break_recovery();

        $display("======================================");
        $display("FINAL UNIFIED RX VERIFICATION SUMMARY");
        $display("======================================");

        $display("Total functional checks : %0d", total_tests);
        $display("Passed functional checks: %0d", passed_tests);
        $display("Failed functional checks: %0d", failed_tests);

        $display("FSM recovery passed: %0d / 3", fault_passed);
        $display("FSM recovery failed: %0d", fault_failed);

        $display("Cross cases passed: %0d / 42", cross_passed);
        $display("Cross bins covered: %0d / 42",
                 $countones(cross_hit_mask));

        $display("Verified data values: %0d / 256",
                 $countones(verified_bytes));

        $display("Framing events: %0d", framing_count);
        $display("Overrun events: %0d", overrun_count);
        $display("False start events: %0d", false_start_count);

        if (total_tests == 1327 &&
            passed_tests == total_tests &&
            failed_tests == 0 &&
            fault_passed == 3 &&
            fault_failed == 0 &&
            cross_passed == 42 &&
            cross_failed == 0 &&
            $countones(cross_hit_mask) == 42 &&
            $countones(verified_bytes) == 256 &&
            framing_count == 2 &&
            overrun_count == 1 &&
            false_start_count == 1)

            $display("UART RX UNIFIED VERIFICATION: PASS");

        else

            $fatal(1, "UART RX UNIFIED VERIFICATION: FAIL");

        $finish;



    end

    // Global simulation watchdog
    initial begin

        #200_000_000;
        $fatal(1, "UART RX SIMULATION TIMEOUT");

    end


    // Explicit SystemVerilog assertion checker

    uart_rx_assertions rx_sva_checker (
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

    initial begin
        $display("RX SVA CHECKER CONNECTED: %m");
    end


    

    uart_rx_coverage rx_cov (
        .clk(clk),
        .rst_n(rst_n),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_ready(rx_ready),
        .rx_busy(rx_busy),
        .framing_error(framing_error),
        .overrun_error(overrun_error),
        .false_start(false_start),
        .rx_state(dut.state)
    );

    task automatic verify_cross(
        input logic [7:0] value,
        input int mismatch
    );

        int old_passed;
        int old_failed;
        int pattern_index;
        realtime bit_period;

        old_passed = passed_tests;
        old_failed = failed_tests;

        bit_period = BIT_NS /
                     (1.0 + mismatch / 100.0);

        case (value)
            8'h00: pattern_index = 0;
            8'hFF: pattern_index = 1;
            8'h55: pattern_index = 2;
            8'hAA: pattern_index = 3;
            8'hA5: pattern_index = 4;
            8'h5A: pattern_index = 5;
            default: $fatal(1, "Invalid coverage pattern");
        endcase

        send_and_check(value, bit_period);

        if (passed_tests == old_passed + 1 &&
            failed_tests == old_failed) begin

            cross_passed++;

            cross_hit_mask[
                (mismatch + 3)*6 + pattern_index
            ] = 1'b1;

            rx_cov.sample_baud(value, mismatch);

            $display(
                "CROSS PASS: DATA=%02h MISMATCH=%0d%%",
                value, mismatch
            );

        end
        else begin

            cross_failed++;

            $error(
                "CROSS FAIL: DATA=%02h MISMATCH=%0d%%",
                value, mismatch
            );

        end

    endtask

    final begin
        $display(
            "INDEPENDENT CROSS BINS: %0d / 42",
            $countones(cross_hit_mask)
        );
    end

task automatic inject_fault(
        input logic [2:0] illegal_state
    );

        int before_count;
        int before_errors;

        @(negedge clk);
        #1;

        before_count = received_count;
        before_errors = (framing_count + overrun_count + false_start_count);

        if (dut.state !== 3'b000 ||
            rx_busy !== 1'b0 ||
            rx_valid !== 1'b0 ||
            dut.rx_sync !== 1'b1)
            $fatal(1, "FAULT PRECONDITION FAILED");

        force dut.sample_count = 4'hF;
        force dut.bit_index = 3'h7;
        force dut.vote_count = 2'h3;
        force dut.shift_reg = 8'hFF;

        case (illegal_state)
            3'b101: force dut.state = 3'b101;
            3'b110: force dut.state = 3'b110;
            3'b111: force dut.state = 3'b111;
            default: $fatal(1, "Invalid fault request");
        endcase

        #1;

        release dut.state;
        release dut.sample_count;
        release dut.bit_index;
        release dut.vote_count;
        release dut.shift_reg;

        #1;

        if (dut.state !== illegal_state ||
            dut.sample_count !== 4'hF ||
            dut.bit_index !== 3'h7 ||
            dut.vote_count !== 2'h3 ||
            dut.shift_reg !== 8'hFF)
            $fatal(1, "FAULT INJECTION NOT RETAINED");

        // Verify default recovery on next clock

        @(posedge clk);
        @(negedge clk);

        if (dut.state === 3'b100 &&
            dut.sample_count === '0 &&
            dut.bit_index === '0 &&
            dut.vote_count === '0 &&
            dut.shift_reg === '0 &&
            rx_valid === 1'b0) begin

            @(posedge clk);
            @(negedge clk);

            if (dut.state === 3'b000 &&
                rx_busy === 1'b0 &&
                rx_valid === 1'b0 &&
                received_count == before_count &&
                (framing_count + overrun_count + false_start_count) == before_errors) begin

                fault_passed++;

                $display(
                    "FSM FAULT %03b: RECOVERY PASS",
                    illegal_state
                );

            end
            else begin
                fault_failed++;
                $error("IDLE RECOVERY FAILED");
            end

        end
        else begin
            fault_failed++;
            $error("DEFAULT RECOVERY FAILED");
        end

    endtask

    // Case 1: Consume old data and accept new data
    // on the same clock edge.

    task automatic test_consume_refill;

        int before_count;
        int before_errors;
        bit refill_ok;

        before_count = received_count;

        before_errors = framing_count +
                        overrun_count +
                        false_start_count;

        refill_ok = 0;

        @(negedge clk);
        rx_ready = 0;

        drive_frame(8'hA5, BIT_NS, 0);

        if (rx_valid !== 1'b1 ||
            rx_data !== 8'hA5)
            $fatal(1, "REFILL PRECONDITION FAILED");

        fork

            begin
                drive_frame(8'h5A, BIT_NS, 0);
            end

            begin

                do begin
                    @(negedge clk);
                end while (
                    !(dut.state == 3'b011 &&
                      dut.sample_count == 4'd9 &&
                      os_tick)
                );

                if (rx_valid !== 1'b1 ||
                    rx_data !== 8'hA5 ||
                    dut.majority_bit !== 1'b1)
                    $fatal(1, "REFILL EDGE PRECONDITION FAILED");

                rx_ready = 1;

                @(posedge clk);
                @(negedge clk);

                refill_ok =
                    rx_valid === 1'b1 &&
                    rx_data === 8'h5A &&
                    received_count == before_count + 1;

            end

        join

        repeat (5) @(negedge clk);
        #1;

        check_result(
            refill_ok &&
            received_count == before_count + 2 &&
            received[before_count] === 8'hA5 &&
            received[before_count+1] === 8'h5A &&
            rx_valid === 1'b0 &&
            framing_count + overrun_count +
            false_start_count == before_errors,
            "SAME_CYCLE_CONSUME_REFILL"
        );

        $display("CONSUME REFILL CHECK EXECUTED");

    endtask


    // Case 2: Reset while unread data is pending.

    task automatic test_reset_pending;

        int before_count;
        int before_errors;

        before_count = received_count;

        before_errors = framing_count +
                        overrun_count +
                        false_start_count;

        @(negedge clk);
        rx_ready = 0;

        drive_frame(8'hC3, BIT_NS, 0);

        if (rx_valid !== 1'b1 ||
            rx_data !== 8'hC3)
            $fatal(1, "PENDING RESET PRECONDITION FAILED");

        @(negedge clk);
        rst_n = 0;

        repeat (5) @(negedge clk);
        #1;

        check_result(
            rx_valid === 1'b0 &&
            rx_data === 8'h00 &&
            rx_busy === 1'b0 &&
            framing_error === 1'b0 &&
            overrun_error === 1'b0 &&
            false_start === 1'b0 &&
            received_count == before_count &&
            framing_count + overrun_count +
            false_start_count == before_errors,
            "RESET_WITH_PENDING_DATA"
        );

        @(negedge clk);

        rx_ready = 1;
        rst_n = 1;

        #(BIT_NS);

        send_and_check(8'h69, BIT_NS);

        $display("PENDING DATA RESET CHECK EXECUTED");

    endtask


    // Case 3: Sustained UART break and recovery.

    task automatic test_break_recovery;

        int before_count;
        int before_frame;
        int before_overrun;
        int before_false;

        bit break_ok;

        before_count = received_count;
        before_frame = framing_count;
        before_overrun = overrun_count;
        before_false = false_start_count;

        @(negedge clk);
        rx_serial = 0;

        #(BIT_NS * 25.0);

        break_ok =
            dut.state === 3'b100 &&
            rx_valid === 1'b0 &&
            rx_busy === 1'b1 &&
            framing_count == before_frame + 1 &&
            received_count == before_count &&
            overrun_count == before_overrun &&
            false_start_count == before_false;

        rx_serial = 1;

        #(BIT_NS * 2.0);

        check_result(
            break_ok &&
            dut.state === 3'b000 &&
            rx_busy === 1'b0 &&
            received_count == before_count &&
            framing_count == before_frame + 1 &&
            overrun_count == before_overrun &&
            false_start_count == before_false,
            "BREAK_RECOVERY"
        );

        send_and_check(8'h96, BIT_NS);

        $display("BREAK RECOVERY CHECK EXECUTED");

    endtask

endmodule



