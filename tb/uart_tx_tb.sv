`timescale 1ns / 1ps

module uart_tx_tb;

    localparam int CLK_FREQ_HZ = 100_000_000;
    localparam int BAUD_RATE   = 115_200;

    localparam realtime BIT_TIME_NS =
        1.0e9 / BAUD_RATE;

    logic clk = 0;
    logic rst_n = 0;

    logic baud_tick;
    logic os_tick;

    logic tx_valid = 0;
    logic [7:0] tx_data = 0;

    logic tx_ready;
    logic tx_serial;
    logic tx_busy;
    logic tx_done;

    int total_tests = 0;
    int passed_tests = 0;
    int failed_tests = 0;

    // UNIFIED_FSM_RECOVERY
    int fault_tests = 0;
    int fault_passed = 0;
    int fault_failed = 0;


    bit [255:0] verified_bytes = '0;

    realtime frame_start;
    realtime frame_duration;

    real functional_coverage;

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

    uart_tx #(
        .DATA_WIDTH(8)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .baud_tick(baud_tick),
        .tx_valid(tx_valid),
        .tx_data(tx_data),
        .tx_ready(tx_ready),
        .tx_serial(tx_serial),
        .tx_busy(tx_busy),
        .tx_done(tx_done)
    );

    uart_tx_assertions sva (
        .clk(clk),
        .rst_n(rst_n),
        .baud_tick(baud_tick),
        .tx_valid(tx_valid),
        .tx_ready(tx_ready),
        .tx_serial(tx_serial),
        .tx_busy(tx_busy),
        .tx_done(tx_done)
    );

    uart_tx_coverage coverage_inst (
        .clk(clk),
        .rst_n(rst_n),
        .tx_valid(tx_valid),
        .tx_ready(tx_ready),
        .tx_data(tx_data)
    );

    always #5 clk = ~clk;

    task automatic inject_fsm_fault(
        input logic [2:0] illegal_state
    );

        int assertion_baseline;

        @(negedge clk);

        fault_tests++;

        assertion_baseline = sva.assertion_failures;

        if (tx_ready !== 1'b1 ||
            tx_busy !== 1'b0 ||
            tx_serial !== 1'b1 ||
            dut.data_reg !== 8'hA5 ||
            dut.bit_index !== 3'd0) begin

            fault_failed++;
            $error("FAULT TEST PRECONDITION FAILED");
            return;

        end

        // Inject a nonzero internal counter value.
        force dut.bit_index = 3'd7;

        case (illegal_state)
            3'b101: force dut.state = 3'b101;
            3'b110: force dut.state = 3'b110;
            3'b111: force dut.state = 3'b111;
            default: $fatal(1, "Invalid injection request");
        endcase

        #1;

        if (dut.state !== illegal_state || dut.bit_index !== 3'd7) begin

            release dut.state;
        release dut.bit_index;

            fault_failed++;

            $error("FAULT INJECTION FAILED");
            return;

        end

        release dut.state;
        release dut.bit_index;

        #1;

        if (dut.state !== illegal_state || dut.bit_index !== 3'd7) begin

            fault_failed++;

            $error("ILLEGAL STATE NOT RETAINED");
            return;

        end

        // Recovery on the next system clock

        @(posedge clk);
        @(negedge clk);

        if (dut.state === 3'b000 &&
            dut.data_reg === '0 &&
            dut.bit_index === '0 &&
            tx_serial === 1'b1 &&
            tx_busy === 1'b0 &&
            tx_ready === 1'b1 &&
            tx_done === 1'b0 &&
            sva.assertion_failures == assertion_baseline) begin

            fault_passed++;

            $display(
                "FSM FAULT %03b: RECOVERY PASS",
                illegal_state
            );

        end
        else begin

            fault_failed++;

            $error(
                "FSM FAULT %03b: RECOVERY FAIL",
                illegal_state
            );

        end

    endtask


    task automatic send_and_check(
        input logic [7:0] expected_data
    );

        logic [7:0] received_data;
        bit frame_error;

        frame_error = 0;
        received_data = '0;

        total_tests++;

        // Drive request away from sampling edge
        @(negedge clk);
        wait (tx_ready === 1'b1);
        @(negedge clk);

        tx_data  = expected_data;
        tx_valid = 1;

        @(posedge clk);
        @(negedge clk);

        tx_valid = 0;

        // Change input after acceptance to check latching
        tx_data = ~expected_data;

        // Independent serial monitor:
        // Does not use DUT state or baud_tick
        @(negedge tx_serial);

        frame_start = $realtime;

        #(BIT_TIME_NS / 2.0);

        if (tx_serial !== 1'b0)
            frame_error = 1;

        for (int i = 0; i < 8; i++) begin
            #(BIT_TIME_NS);
            received_data[i] = tx_serial;
        end

        #(BIT_TIME_NS);

        if (tx_serial !== 1'b1)
            frame_error = 1;

        wait (tx_done === 1'b1);

        frame_duration = $realtime - frame_start;

        // Frame duration tolerance: two clock periods
        if ((frame_duration < 10.0*BIT_TIME_NS - 20.0) ||
            (frame_duration > 10.0*BIT_TIME_NS + 20.0))
            frame_error = 1;

        if (received_data === expected_data &&
            !frame_error) begin

            passed_tests++;
            verified_bytes[expected_data] = 1;

        end
        else begin

            failed_tests++;

            $error(
                "TX FAIL expected=%02h received=%02h frame_error=%0b",
                expected_data, received_data, frame_error
            );

        end

        @(negedge clk);

    endtask

    task automatic reset_during_frame();

        @(negedge clk);
        wait (tx_ready === 1'b1);
        @(negedge clk);

        tx_valid = 1;
        tx_data = 8'h00;

        @(posedge clk);
        @(negedge clk);

        tx_valid = 0;

        @(negedge tx_serial);

        #(BIT_TIME_NS * 2.0);

        @(negedge clk);
        rst_n = 0;

        repeat (3) @(negedge clk);

        total_tests++;

        if (tx_serial === 1'b1 &&
            tx_busy === 1'b0 &&
            tx_done === 1'b0) begin

            passed_tests++;
            $display("MID-FRAME RESET: PASS");

        end
        else begin

            failed_tests++;
            $error("MID-FRAME RESET: FAIL");

        end

        rst_n = 1;

        repeat (3) @(negedge clk);

    endtask

    initial begin

        $display("======================================");
        $display("INDUSTRIAL UART TX VERIFICATION");
        $display("======================================");

        repeat (5) @(negedge clk);
        rst_n = 1;

        $display("PHASE 1: DIRECTED TESTS");

        send_and_check(8'h00);
        send_and_check(8'hFF);
        send_and_check(8'hA5);
        send_and_check(8'h5A);
        send_and_check(8'h55);
        send_and_check(8'hAA);

        $display("PHASE 2: EXHAUSTIVE BYTE TESTS");

        for (int i = 0; i < 256; i++)
            send_and_check(8'(i));

        $display("PHASE 3: RANDOM TESTS");

        repeat (1000)
            send_and_check(8'($urandom));

        $display("PHASE 4: RESET DURING TRANSMISSION");

        reset_during_frame();

        // Verify recovery after reset
        send_and_check(8'hA5);

        repeat (5) @(negedge clk);

        $display("PHASE 5: UNIFIED FSM FAULT RECOVERY");

        inject_fsm_fault(3'b101);
        send_and_check(8'hA5);

        inject_fsm_fault(3'b110);
        send_and_check(8'hA5);

        inject_fsm_fault(3'b111);
        send_and_check(8'hA5);

        repeat (5) @(negedge clk);

        $display("--------------------------------------");
        $display("FSM fault tests  : %0d", fault_tests);
        $display("FSM fault passed : %0d", fault_passed);
        $display("FSM fault failed : %0d", fault_failed);
        $display("--------------------------------------");

        functional_coverage =
            coverage_inst.get_coverage();

        $display("======================================");
        $display("UART TX VERIFICATION SUMMARY");
        $display("======================================");

        $display("Total tests        : %0d", total_tests);
        $display("Passed tests       : %0d", passed_tests);
        $display("Failed tests       : %0d", failed_tests);

        $display("Verified bytes     : %0d / 256",
                 $countones(verified_bytes));

        $display("Runtime covergroup coverage: %0.2f%%",
                 functional_coverage);

        $display("Assertion failures : %0d",
                 sva.assertion_failures);

        $display("Nominal bit time   : %0.3f ns",
                 BIT_TIME_NS);

        $display("Last frame duration: %0.3f ns",
                 frame_duration);

        if (fault_tests == 3 &&
            fault_passed == 3 &&
            fault_failed == 0 &&
            total_tests == 1267 &&
            passed_tests == total_tests &&
            failed_tests == 0 &&
            sva.assertion_failures == 0 &&
            $countones(verified_bytes) == 256 )

            $display("UNIFIED TX REGRESSION: PASS");

        else
            $fatal(1, "UNIFIED TX REGRESSION: FAIL");

        $finish;

    end

    // Global watchdog: 200 ms
    initial begin
        #200_000_000;
        $fatal(1, "UART TX SIMULATION TIMEOUT");
    end

endmodule



