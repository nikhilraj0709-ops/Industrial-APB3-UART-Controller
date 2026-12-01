`timescale 1ns / 1ps

module uart_tx_assertion_test;

    logic clk = 0;
    logic rst_n = 0;
    logic baud_tick = 0;
    logic tx_valid = 0;
    logic tx_ready = 0;
    logic tx_serial = 1;
    logic tx_busy = 0;
    logic tx_done = 0;

    int baseline;
    int passed = 0;
    int failed = 0;

    always #5 clk = ~clk;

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

    task automatic clean_inputs();
        @(negedge clk);

        rst_n     = 1;
        baud_tick = 0;
        tx_valid  = 0;
        tx_ready  = 1;
        tx_serial = 1;
        tx_busy   = 0;
        tx_done   = 0;

        repeat (4) @(negedge clk);
    endtask

    task automatic check_result(
        input string test_name,
        input int expected
    );

        int detected;

        detected = sva.assertion_failures - baseline;

        if (detected == expected) begin
            passed++;
            $display(
                "%s: PASS | Expected=%0d Detected=%0d",
                test_name, expected, detected
            );
        end
        else begin
            failed++;
            $display(
                "%s: FAIL | Expected=%0d Detected=%0d",
                test_name, expected, detected
            );
        end

    endtask

    initial begin

        $display("========================================");
        $display("UART TX COMPLETE ASSERTION SELF-TEST");
        $display("========================================");

        repeat (5) @(negedge clk);

        clean_inputs();

        if (sva.assertion_failures != 0)
            $fatal(1, "BASELINE FAILURE");

        $display("BASELINE CHECK: PASS");

        // TC01: Idle line violation
        baseline = sva.assertion_failures;

        baud_tick = 1;

        @(negedge clk);
        tx_serial = 0;

        @(negedge clk);
        tx_serial = 1;

        @(negedge clk);
        baud_tick = 0;

        repeat (3) @(negedge clk);

        check_result("TC01_IDLE_HIGH", 1);

        clean_inputs();

        // TC02: Ready and busy overlap
        baseline = sva.assertion_failures;

        tx_ready = 1;
        tx_busy  = 1;

        @(negedge clk);
        tx_busy = 0;

        repeat (3) @(negedge clk);

        check_result("TC02_READY_BUSY", 1);

        clean_inputs();

        // TC03: Handshake without busy activation
        baseline = sva.assertion_failures;

        tx_valid = 1;
        tx_ready = 1;
        tx_busy  = 0;

        @(negedge clk);
        tx_valid = 0;

        repeat (3) @(negedge clk);

        check_result("TC03_HANDSHAKE", 1);

        clean_inputs();

        // TC04: Done pulse longer than one cycle
        baseline = sva.assertion_failures;

        tx_done = 1;

        repeat (2) @(negedge clk);

        tx_done = 0;

        repeat (3) @(negedge clk);

        check_result("TC04_DONE_PULSE", 1);

        clean_inputs();

        // TC05: Completion without valid idle status
        baseline = sva.assertion_failures;

        tx_done  = 1;
        tx_ready = 0;
        tx_busy  = 1;

        @(negedge clk);

        tx_done  = 0;
        tx_busy  = 0;
        tx_ready = 1;

        repeat (3) @(negedge clk);

        check_result("TC05_DONE_IDLE", 1);

        clean_inputs();

        // TC06: Serial transition outside baud boundary
        baseline = sva.assertion_failures;

        tx_busy  = 1;
        tx_ready = 0;

        repeat (2) @(negedge clk);

        tx_serial = 0;

        @(negedge clk);

        // Permit the subsequent rising transition
        baud_tick = 1;

        @(negedge clk);
        tx_serial = 1;

        @(negedge clk);
        baud_tick = 0;
        tx_busy   = 0;
        tx_ready  = 1;

        repeat (3) @(negedge clk);

        check_result("TC06_SERIAL_TIMING", 1);

        clean_inputs();

        // TC07: Invalid output during synchronous reset
        baseline = sva.assertion_failures;

        rst_n   = 0;
        tx_busy = 1;

        @(negedge clk);

        // Keep invalid busy for the reset check
        @(negedge clk);

        tx_busy = 0;

        repeat (2) @(negedge clk);

        rst_n = 1;

        repeat (3) @(negedge clk);

        check_result("TC07_RESET", 1);

        $display("========================================");
        $display("ASSERTION VALIDATION SUMMARY");
        $display("========================================");

        $display("Total scenarios     : 7");
        $display("Passed scenarios    : %0d", passed);
        $display("Failed scenarios    : %0d", failed);
        $display("Detected violations : %0d",
                 sva.assertion_failures);

        if (passed == 7 &&
            failed == 0 &&
            sva.assertion_failures == 7)
            $display("ALL ASSERTION SELF-TESTS: PASS");
        else
            $fatal(1, "ASSERTION VALIDATION FAILED");

        $finish;

    end

    initial begin
        #10000;
        $fatal(1, "ASSERTION VALIDATION TIMEOUT");
    end

endmodule
