`timescale 1ns/1ps

module tb_gapless_reset_idle;

    localparam integer BIT_NS = 1000;

    logic clk = 0;
    always #5 clk = ~clk;

    logic rst_n = 0;
    logic baud_tick = 0;

    logic tx_valid = 0;
    logic [7:0] tx_data = 0;

    logic [1:0] parity_mode = 0;
    logic two_stop_bits = 0;

    wire tx_ready;
    wire tx_serial;
    wire tx_busy;
    wire tx_done;

    integer divider = 0;

    integer reset_tests = 0;
    integer recovery_tests = 0;
    integer idle_tests = 0;
    integer sparse_frames = 0;

    integer accepted = 0;
    integer completed = 0;

    integer errors = 0;
    integer serial_checks = 0;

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

    always @(posedge clk) begin

        if (!rst_n) begin

            accepted <= 0;
            completed <= 0;

        end else begin

            if (tx_valid && tx_ready)
                accepted <= accepted + 1;

            if (tx_done)
                completed <= completed + 1;

            if (completed > accepted)
                $fatal(1,"DUPLICATE COMPLETION");

        end

    end

    function automatic logic [1:0] get_parity(
        input integer f
    );

        case (f / 2)

            0: return 2'b00;
            1: return 2'b01;
            default: return 2'b10;

        endcase

    endfunction

    function automatic integer frame_bits(
        input integer f
    );

        return 10 +
               ((f >= 2) ? 1 : 0) +
               (f % 2);

    endfunction

    task automatic check(
        input bit condition,
        input string message
    );

        begin

            if (!condition) begin

                errors++;

                $display(
                    "CHECK_FAILURE: %s",
                    message
                );

            end

        end

    endtask

    task automatic apply_reset;

        begin

            @(negedge clk);

            rst_n = 0;
            tx_valid = 0;

            repeat (5) @(negedge clk);

            check(
                tx_serial === 1'b1,
                "RESET SERIAL NOT HIGH"
            );

            check(
                tx_busy === 1'b0,
                "RESET BUSY NOT CLEARED"
            );

            check(
                tx_done === 1'b0,
                "RESET DONE NOT CLEARED"
            );

            check(
                tx_ready === 1'b0,
                "RESET READY ASSERTED"
            );

            rst_n = 1;

            repeat (5) @(negedge clk);

            check(
                tx_ready === 1'b1,
                "READY NOT RECOVERED"
            );

            check(
                tx_serial === 1'b1,
                "IDLE SERIAL NOT HIGH"
            );

        end

    endtask

    task automatic offer_byte(
        input logic [7:0] value,
        input integer f
    );

        begin

            @(negedge clk);

            tx_data = value;
            parity_mode = get_parity(f);
            two_stop_bits = (f % 2) != 0;

            tx_valid = 1;

            do begin

                @(posedge clk);

            end while (!tx_ready);

            @(negedge clk);

            tx_valid = 0;

        end

    endtask

    task automatic monitor_frame(
        input logic [7:0] value,
        input integer f
    );

        integer b;
        logic expected_parity;

        begin

            @(negedge tx_serial);

            #(BIT_NS/2);

            serial_checks++;

            check(
                tx_serial === 1'b0,
                "INVALID START BIT"
            );

            for (b=0; b<8; b++) begin

                #(BIT_NS);

                serial_checks++;

                check(
                    tx_serial === value[b],
                    "INVALID DATA BIT"
                );

            end

            if (f >= 2) begin

                expected_parity =
                    (f >= 4) ?
                    (~^value) :
                    (^value);

                #(BIT_NS);

                serial_checks++;

                check(
                    tx_serial === expected_parity,
                    "INVALID PARITY BIT"
                );

            end

            #(BIT_NS);

            serial_checks++;

            check(
                tx_serial === 1'b1,
                "INVALID STOP BIT"
            );

            if ((f % 2) != 0) begin

                #(BIT_NS);

                serial_checks++;

                check(
                    tx_serial === 1'b1,
                    "INVALID SECOND STOP BIT"
                );

            end

        end

    endtask

    task automatic verify_single(
        input logic [7:0] value,
        input integer f
    );

        integer old_accepted;
        integer old_completed;

        begin

            old_accepted = accepted;
            old_completed = completed;

            fork

                offer_byte(value,f);

                monitor_frame(value,f);

            join

            #(BIT_NS*2);

            check(
                accepted == old_accepted+1,
                "ACCEPT COUNT ERROR"
            );

            check(
                completed == old_completed+1,
                "COMPLETION COUNT ERROR"
            );

            check(
                tx_busy === 1'b0,
                "BUSY NOT CLEARED"
            );

            check(
                tx_serial === 1'b1,
                "SERIAL NOT IDLE"
            );

            check(
                tx_ready === 1'b1,
                "READY NOT RESTORED"
            );

        end

    endtask

    task automatic check_idle(
        input integer cycles
    );

        integer old_completed;
        integer old_accepted;

        begin

            old_completed = completed;
            old_accepted = accepted;

            repeat (cycles) begin

                @(negedge clk);

                check(
                    tx_serial === 1'b1 &&
                    tx_busy === 1'b0 &&
                    tx_done === 1'b0 &&
                    tx_ready === 1'b1,
                    "UNEXPECTED IDLE ACTIVITY"
                );

            end

            check(
                completed == old_completed &&
                accepted == old_accepted,
                "UNEXPECTED IDLE TRANSACTION"
            );

            idle_tests++;

        end

    endtask

    task automatic reset_during_bit(
        input integer f,
        input integer position
    );

        begin

            apply_reset();

            fork

                offer_byte(8'hA5,f);

                begin

                    @(negedge tx_serial);

                    #(
                        position*BIT_NS +
                        BIT_NS/2
                    );

                    apply_reset();

                end

            join

            reset_tests++;

            check(
                completed == 0 &&
                accepted == 0,
                "RESET COUNTERS NOT CLEARED"
            );

            check_idle(120);

            verify_single(
                8'h5A ^ 8'(position),
                f
            );

            recovery_tests++;

        end

    endtask

    initial begin : main

        integer f;
        integer p;
        integer k;

        $display(
            "GAPLESS TX RESET AND IDLE REGRESSION"
        );

        apply_reset();

        // Reset at every serial bit position
        // across all six UART formats.

        for (f=0; f<6; f++) begin

            for (
                p=0;
                p<frame_bits(f);
                p++
            ) begin

                reset_during_bit(f,p);

            end

            $display(
                "FORMAT_%0d_RESET_MATRIX_COMPLETE",
                f
            );

        end

        // Sparse and discontinuous traffic.

        apply_reset();

        for (k=0; k<128; k++) begin

            check_idle(
                20 + ((k*37) % 300)
            );

            verify_single(
                8'(k*73+19),
                k%6
            );

            sparse_frames++;

        end

        check_idle(2000);

        $display("");
        $display(
            "========================================"
        );

        $display(
            "RESET AND IDLE REGRESSION SUMMARY"
        );

        $display(
            "========================================"
        );

        $display(
            "RESET_INTERRUPTION_TESTS=%0d/67",
            reset_tests
        );

        $display(
            "RESET_RECOVERY_FRAMES=%0d/67",
            recovery_tests
        );

        $display(
            "SPARSE_TRAFFIC_FRAMES=%0d/128",
            sparse_frames
        );

        $display(
            "IDLE_CHECK_WINDOWS=%0d/196",
            idle_tests
        );

        $display(
            "SERIAL_BIT_CHECKS=%0d",
            serial_checks
        );

        $display(
            "TOTAL_ERRORS=%0d",
            errors
        );

        if (
            reset_tests == 67 &&
            recovery_tests == 67 &&
            sparse_frames == 128 &&
            idle_tests == 196 &&
            errors == 0
        ) begin

            $display(
                "RESET_IDLE_GATE=PASS"
            );

        end else begin

            $display(
                "RESET_IDLE_GATE=FAIL"
            );

            $fatal(
                1,
                "RESET IDLE REGRESSION FAILED"
            );

        end

        $display(
            "========================================"
        );

        $finish;

    end

    initial begin

        #20000000;

        $fatal(1,"WATCHDOG TIMEOUT");

    end

endmodule
