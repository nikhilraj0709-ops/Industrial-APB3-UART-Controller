`timescale 1ns / 1ps

module uart_tx_configurable_tb;

    logic clk = 0;
    logic rst_n = 0;

    logic baud_tick;
    logic os_tick;

    logic tx_valid = 0;
    logic [7:0] tx_data = 0;

    logic [1:0] parity_mode = 0;
    logic two_stop_bits = 0;

    logic tx_ready;
    logic tx_serial;
    logic tx_busy;
    logic tx_done;

    int passed_frames = 0;
    int failed_frames = 0;

    int exhaustive_passed = 0;
    int reserved_passed = 0;
    int config_change_passed = 0;

    bit reset_passed = 0;
    bit fault_passed = 0;

    bit [1535:0] frame_hit_mask = '0;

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

    // Transaction-level functional coverage

    covergroup cg_frame with function sample(
        logic [7:0] data,
        logic [1:0] parity,
        bit stops
    );

        option.per_instance = 1;

        cp_data: coverpoint data {
            bins values[] = {[0:255]};
        }

        cp_parity: coverpoint parity {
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

    // Protocol assertions

    A01_READY_BUSY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            tx_ready == !tx_busy
        )
        else $error("A01: READY BUSY mismatch");

    A02_DONE_PULSE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            tx_done |=> !tx_done
        )
        else $error("A02: DONE pulse too long");

    A03_DONE_IDLE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            tx_done |-> (tx_ready &&
                         !tx_busy &&
                         tx_serial)
        )
        else $error("A03: Invalid completion");

    A04_UNKNOWN_OUTPUT:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            !$isunknown({
                tx_ready,
                tx_busy,
                tx_serial,
                tx_done
            })
        )
        else $error("A04: Unknown TX output");

    A05_IDLE_LINE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            tx_ready |-> tx_serial
        )
        else $error("A05: Idle line is not high");

    // Independent frame reference model

    function automatic logic expected_parity(
        input logic [7:0] value,
        input logic [1:0] mode
    );

        int ones;

        ones = 0;

        for (int i = 0; i < 8; i++)
            if (value[i])
                ones++;

        case (mode)

            2'b01: expected_parity = (ones % 2);

            2'b10: expected_parity = !(ones % 2);

            default: expected_parity = 0;

        endcase

    endfunction

    // Check that the serial output remains stable
    // between baud ticks and changes correctly at
    // the next baud boundary.

    task automatic expect_next_tick(
        input logic expected_bit,
        input bit expected_done
    );

        logic previous_bit;
        bit tick_seen;

        previous_bit = tx_serial;
        tick_seen = 0;

        while (!tick_seen) begin

            @(posedge clk);

            tick_seen = (baud_tick === 1'b1);

            #1;

            if (!tick_seen) begin

                if (tx_serial !== previous_bit ||
                    tx_done !== 1'b0 ||
                    tx_busy !== 1'b1 ||
                    tx_ready !== 1'b0)

                    $fatal(1,
                        "Unexpected change between baud ticks");

            end

        end

        if (tx_serial !== expected_bit ||
            tx_done !== expected_done ||
            tx_busy !== !expected_done ||
            tx_ready !== expected_done) begin

            failed_frames++;

            $fatal(1,
                "Frame mismatch: serial=%b expected=%b done=%b expected_done=%b",
                tx_serial, expected_bit,
                tx_done, expected_done);

        end

    endtask


    task automatic accept_frame(
        input logic [7:0] value,
        input logic [1:0] mode,
        input bit stops
    );

        @(negedge clk);

        if (tx_ready !== 1'b1 ||
            tx_busy !== 1'b0 ||
            tx_serial !== 1'b1)

            $fatal(1, "TX not ready");

        tx_data = value;
        parity_mode = mode;
        two_stop_bits = stops;
        tx_valid = 1;

        @(posedge clk);
        #1;

        if (tx_busy !== 1'b1 ||
            tx_ready !== 1'b0 ||
            tx_serial !== 1'b1 ||
            tx_done !== 1'b0)

            $fatal(1, "Handshake failure");

        @(negedge clk);

        tx_valid = 0;

    endtask


    task automatic verify_frame(
        input logic [7:0] value,
        input logic [1:0] mode,
        input bit stops,
        input bit change_config,
        input bit sample_coverage
    );

        logic parity_bit;
        int coverage_index;

        parity_bit = expected_parity(value, mode);

        accept_frame(value, mode, stops);

        // Start bit

        expect_next_tick(1'b0, 0);

        // Change external inputs while busy.
        // The accepted frame must remain unchanged.

        if (change_config) begin

            @(negedge clk);

            tx_data = ~value;

            parity_mode =
                (mode == 2'b01) ? 2'b10 : 2'b01;

            two_stop_bits = !stops;

        end

        // Eight data bits, LSB first

        for (int i = 0; i < 8; i++)
            expect_next_tick(value[i], 0);

        // Optional parity bit

        if (mode == 2'b01 ||
            mode == 2'b10)

            expect_next_tick(parity_bit, 0);

        // First stop bit

        expect_next_tick(1'b1, 0);

        // Optional second stop bit

        if (stops)
            expect_next_tick(1'b1, 0);

        // Completion after the full stop interval

        expect_next_tick(1'b1, 1);

        @(posedge clk);
        #1;

        if (tx_done !== 1'b0 ||
            tx_ready !== 1'b1 ||
            tx_busy !== 1'b0 ||
            tx_serial !== 1'b1)

            $fatal(1, "Invalid completion recovery");

        passed_frames++;

        if (change_config)
            config_change_passed++;

        if (sample_coverage) begin

            coverage_index =
                (int'(mode)*2 + int'(stops))*256
                + int'(value);

            frame_hit_mask[coverage_index] = 1;

            frame_cov.sample(value, mode, stops);

            exhaustive_passed++;

        end

        if (mode == 2'b11)
            reserved_passed++;

    endtask


    // Reset during an active frame

    task automatic test_reset_midframe;

        accept_frame(8'hA5, 2'b10, 1);

        expect_next_tick(1'b0, 0);
        expect_next_tick(1'b1, 0);

        @(negedge clk);

        rst_n = 0;

        repeat (5) @(negedge clk);

        #1;

        if (tx_serial !== 1'b1 ||
            tx_busy !== 1'b0 ||
            tx_ready !== 1'b1 ||
            tx_done !== 1'b0)

            $fatal(1, "Midframe reset failed");

        @(negedge clk);

        rst_n = 1;

        verify_frame(8'hC3, 2'b01, 1, 0, 0);

        reset_passed = 1;

        $display("MIDFRAME RESET: PASS");

    endtask


    // Controlled illegal FSM state injection

    task automatic test_illegal_state;

        accept_frame(8'h5A, 2'b01, 1);

        expect_next_tick(1'b0, 0);

        @(negedge clk);
        #1;

        force dut.state = 3'b111;

        #1;

        release dut.state;

        #1;

        if (dut.state !== 3'b111)
            $fatal(1, "Fault injection not retained");

        @(posedge clk);
        #1;

        if (dut.state !== 3'b000 ||
            tx_serial !== 1'b1 ||
            tx_ready !== 1'b1 ||
            tx_busy !== 1'b0 ||
            tx_done !== 1'b0)

            $fatal(1, "Illegal FSM recovery failed");

        verify_frame(8'h96, 2'b00, 0, 0, 0);

        fault_passed = 1;

        $display("ILLEGAL FSM RECOVERY: PASS");

    endtask


    initial begin

        $display("====================================");
        $display("CONFIGURABLE UART TX VERIFICATION");
        $display("====================================");

        repeat (5) @(negedge clk);

        rst_n = 1;

        // All 256 byte values in all six formats

        for (int p = 0; p < 3; p++) begin

            for (int s = 0; s < 2; s++) begin

                for (int d = 0; d < 256; d++) begin

                    verify_frame(
                        8'(d),
                        2'(p),
                        1'(s),
                        1'(d % 2),
                        1
                    );

                end

                $display(
                    "FORMAT PASS: PARITY=%0d STOPS=%0d BYTES=256",
                    p, s+1
                );

            end

        end

        // Reserved mode must behave as no parity

        verify_frame(8'hA5, 2'b11, 0, 1, 0);
        verify_frame(8'h5A, 2'b11, 1, 1, 0);

        $display("RESERVED PARITY CONFIGURATION: PASS");

        test_reset_midframe();

        test_illegal_state();

        $display("====================================");
        $display("CONFIGURABLE TX FINAL SUMMARY");
        $display("====================================");

        $display("Passed frames: %0d", passed_frames);
        $display("Failed frames: %0d", failed_frames);

        $display("Exhaustive cases: %0d / 1536",
                 exhaustive_passed);

        $display("Independent cross bins: %0d / 1536",
                 $countones(frame_hit_mask));

        $display("Configuration change cases: %0d",
                 config_change_passed);

        $display("Reserved cases: %0d / 2",
                 reserved_passed);

        $display("Reset recovery: %0d", reset_passed);
        $display("FSM recovery: %0d", fault_passed);

        $display("Functional coverage: %0.2f%%",
                 frame_cov.get_inst_coverage());

        if (passed_frames == 1540 &&
            failed_frames == 0 &&
            exhaustive_passed == 1536 &&
            $countones(frame_hit_mask) == 1536 &&
            config_change_passed == 770 &&
            reserved_passed == 2 &&
            reset_passed &&
            fault_passed)

            $display("CONFIGURABLE UART TX: PASS");

        else

            $fatal(1, "CONFIGURABLE UART TX: FAIL");

        $finish;

    end

    // Global simulation watchdog

    initial begin

        #250_000_000;

        $fatal(1, "CONFIGURABLE TX TIMEOUT");

    end

endmodule
