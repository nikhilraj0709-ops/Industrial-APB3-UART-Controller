`timescale 1ns / 1ps

module uart_tx_fsm_recovery_tb;

    logic clk = 0;
    logic rst_n = 0;
    logic baud_tick = 0;

    logic tx_valid = 0;
    logic [7:0] tx_data = 0;

    logic tx_ready;
    logic tx_serial;
    logic tx_busy;
    logic tx_done;

    int passed = 0;
    int failed = 0;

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

    always #5 clk = ~clk;

    task automatic check_idle(
        input string test_name
    );

        if (tx_serial === 1'b1 &&
            tx_busy   === 1'b0 &&
            tx_ready  === 1'b1 &&
            tx_done   === 1'b0 &&
            dut.state === 3'b000 &&
            dut.bit_index === '0 &&
            dut.data_reg  === '0) begin

            passed++;

            $display("%s: PASS", test_name);

        end
        else begin

            failed++;

            $error("%s: FAIL", test_name);

        end

    endtask

    initial begin

        $display("======================================");
        $display("UART TX FSM FAULT RECOVERY TEST");
        $display("======================================");

        repeat (5) @(negedge clk);

        rst_n = 1;

        repeat (2) @(negedge clk);

        check_idle("TC01_RESET_BASELINE");

        // Inject illegal FSM encoding 101

        @(negedge clk);

        force dut.state = 3'b101;

        #1;

        release dut.state;

        @(posedge clk);
        @(negedge clk);

        check_idle("TC02_ILLEGAL_STATE_101");

        // Inject illegal FSM encoding 110

        @(negedge clk);

        force dut.state = 3'b110;

        #1;

        release dut.state;

        @(posedge clk);
        @(negedge clk);

        check_idle("TC03_ILLEGAL_STATE_110");

        // Inject illegal FSM encoding 111

        @(negedge clk);

        force dut.state = 3'b111;

        #1;

        release dut.state;

        @(posedge clk);
        @(negedge clk);

        check_idle("TC04_ILLEGAL_STATE_111");

        // Verify new request after fault recovery

        @(negedge clk);

        tx_valid = 1;
        tx_data  = 8'hA5;

        @(negedge clk);

        tx_valid = 0;

        if (tx_busy === 1'b1 &&
            tx_ready === 1'b0 &&
            dut.data_reg === 8'hA5) begin

            passed++;
            $display("TC05_POST_FAULT_HANDSHAKE: PASS");

        end
        else begin

            failed++;
            $error("TC05_POST_FAULT_HANDSHAKE: FAIL");

        end

        // Verify reset restores normal operation

        @(negedge clk);

        rst_n = 0;

        repeat (3) @(negedge clk);

        rst_n = 1;

        repeat (2) @(negedge clk);

        check_idle("TC06_POST_FAULT_RESET");

        $display("======================================");
        $display("FSM RECOVERY VERIFICATION SUMMARY");
        $display("======================================");

        $display("Total tests  : 6");
        $display("Passed tests : %0d", passed);
        $display("Failed tests : %0d", failed);

        if (passed == 6 && failed == 0)
            $display("FSM RECOVERY VERIFICATION: PASS");
        else
            $fatal(1, "FSM RECOVERY VERIFICATION: FAIL");

        $finish;

    end

    initial begin
        #10000;
        $fatal(1, "FSM RECOVERY TEST TIMEOUT");
    end

endmodule
