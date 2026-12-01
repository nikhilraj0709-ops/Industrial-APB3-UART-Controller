`timescale 1ns / 1ps

module uart_buffered_random_tb;

    localparam int DEPTH = 16;

    localparam real BIT_PERIOD = 1.0e9 / 115200.0;

    logic clk = 0;
    logic rst_n = 0;

    always #5 clk = ~clk;

    logic [7:0] tx_data = 0;
    logic tx_valid = 0;
    logic tx_ready;

    logic [1:0] tx_parity_mode = 0;
    logic tx_two_stop_bits = 0;

    logic [7:0] rx_data;
    logic rx_valid;
    logic rx_ready = 0;

    logic [1:0] rx_parity_mode = 0;
    logic rx_two_stop_bits = 0;

    logic tx_serial;
    logic rx_serial = 1;

    logic tx_busy, tx_done;
    logic rx_busy, uart_busy;

    logic parity_error;
    logic framing_error;
    logic overrun_error;
    logic false_start;
    logic rx_error;

    logic tx_fifo_full;
    logic tx_fifo_empty;
    logic tx_fifo_almost_full;
    logic tx_fifo_almost_empty;

    logic [4:0] tx_fifo_count;

    logic rx_fifo_full;
    logic rx_fifo_empty;
    logic rx_fifo_almost_full;
    logic rx_fifo_almost_empty;

    logic [4:0] rx_fifo_count;

    logic tx_backpressure;
    logic rx_pending;
    logic fifo_internal_error;

    uart_buffered dut (.*);

    logic [7:0] received [0:4095];

    int rx_received = 0;
    int tx_accepted = 0;
    int tx_completed = 0;

    int parity_errors = 0;
    int framing_errors = 0;
    int overrun_errors = 0;
    int false_starts = 0;

    int backpressure_cycles = 0;
    int duplex_cycles = 0;

    int tx_full_swaps = 0;
    int rx_full_swaps = 0;

    int passed = 0;

    // Host transaction monitor

    always @(posedge clk) begin

        if (rst_n) begin

            if (tx_valid && tx_ready)
                tx_accepted++;

            if (tx_done)
                tx_completed++;

            if (rx_valid && rx_ready) begin

                if ((^rx_data) === 1'bx)
                    $fatal(1, "UNKNOWN RX DATA");

                received[rx_received] = rx_data;

                rx_received++;

            end

            if (parity_error)
                parity_errors++;

            if (framing_error)
                framing_errors++;

            if (overrun_error)
                overrun_errors++;

            if (false_start)
                false_starts++;

            if (tx_backpressure)
                backpressure_cycles++;

            if (tx_busy && rx_busy)
                duplex_cycles++;

            if (tx_fifo_full &&
                dut.tx_fifo_wr_en &&
                dut.tx_fifo_rd_en)
                tx_full_swaps++;

            if (rx_fifo_full &&
                dut.rx_fifo_wr_en &&
                dut.rx_fifo_rd_en)
                rx_full_swaps++;

            if (fifo_internal_error !== 1'b0)
                $fatal(1, "INTERNAL FIFO ERROR");

        end

    end

    // Integration assertions

    A01_RX_STABILITY: assert property (
        @(posedge clk) disable iff (!rst_n)
        rx_valid && !rx_ready
        |=> rx_valid && $stable(rx_data)
    ) else $error("A01: RX backpressure stability");

    A02_TX_COUNT: assert property (
        @(posedge clk) disable iff (!rst_n)
        tx_fifo_count <= DEPTH
    ) else $error("A02: TX FIFO count invalid");

    A03_RX_COUNT: assert property (
        @(posedge clk) disable iff (!rst_n)
        rx_fifo_count <= DEPTH
    ) else $error("A03: RX FIFO count invalid");

    A04_INTERNAL_ERROR: assert property (
        @(posedge clk) disable iff (!rst_n)
        !fifo_internal_error
    ) else $error("A04: FIFO handshake failure");

    A05_BUSY: assert property (
        @(posedge clk) disable iff (!rst_n)
        !tx_fifo_empty |-> tx_busy
    ) else $error("A05: Queued TX not busy");

    A06_TX_DONE: assert property (
        @(posedge clk) disable iff (!rst_n)
        tx_done |=> !tx_done
    ) else $error("A06: TX done held");

    A07_TX_HOST_STABILITY: assert property (
        @(posedge clk) disable iff (!rst_n)
        tx_valid && !tx_ready
        |=> tx_valid &&
        $stable({tx_data,tx_parity_mode,tx_two_stop_bits})
    ) else $error("A07: Host changed stalled TX");

    A08_ERROR_SUMMARY: assert property (
        @(posedge clk) disable iff (!rst_n)
        rx_error ==
        (parity_error || framing_error ||
         overrun_error || false_start)
    ) else $error("A08: RX error summary mismatch");

    A09_RX_VALID: assert property (
        @(posedge clk) disable iff (!rst_n)
        rx_valid == !rx_fifo_empty
    ) else $error("A09: RX valid mismatch");

    // Reset helper

    task automatic reset_dut;

        @(negedge clk);

        rst_n = 0;
        tx_valid = 0;
        rx_ready = 0;
        rx_serial = 1;

        repeat (5) @(negedge clk);

        if (tx_fifo_count !== 0 ||
            rx_fifo_count !== 0 ||
            tx_busy !== 0 ||
            rx_busy !== 0 ||
            rx_valid !== 0 ||
            rx_pending !== 0 ||
            tx_serial !== 1)
            $fatal(1, "RESET FAILED");

        rst_n = 1;

        repeat (4) @(negedge clk);

    endtask

    // Independent parity reference

    function automatic logic parity_model(
        input logic [7:0] value,
        input logic [1:0] mode
    );

        int ones;

        ones = 0;

        for (int i = 0; i < 8; i++)
            if (value[i])
                ones++;

        parity_model = (ones % 2) != 0;

        if (mode == 2)
            parity_model = !parity_model;

    endfunction

    // Host TX driver

    task automatic send_tx(
        input logic [7:0] value,
        input logic [1:0] mode,
        input logic stops
    );

        @(negedge clk);

        tx_data = value;
        tx_parity_mode = mode;
        tx_two_stop_bits = stops;
        tx_valid = 1;

        do begin

            @(posedge clk);

        end while (tx_ready !== 1'b1);

        @(negedge clk);

        tx_valid = 0;

    endtask

    // Independent serial TX decoder

    task automatic expect_tx(
        input logic [7:0] value,
        input logic [1:0] mode,
        input logic stops
    );

        logic [7:0] decoded;

        @(negedge tx_serial);

        #(BIT_PERIOD/2.0);

        if (tx_serial !== 0)
            $fatal(1, "INVALID TX START");

        for (int i = 0; i < 8; i++) begin

            #(BIT_PERIOD);

            decoded[i] = tx_serial;

        end

        if (decoded !== value)
            $fatal(1,
                "TX ORDER/DATA ERROR EXPECTED=%h ACTUAL=%h",
                value,decoded);

        if (mode == 1 || mode == 2) begin

            #(BIT_PERIOD);

            if (tx_serial !== parity_model(value,mode))
                $fatal(1, "TX PARITY MISMATCH");

        end

        #(BIT_PERIOD);

        if (tx_serial !== 1)
            $fatal(1, "TX STOP BIT ERROR");

        if (stops) begin

            #(BIT_PERIOD);

            if (tx_serial !== 1)
                $fatal(1, "TX SECOND STOP ERROR");

        end

    endtask

    // Independent serial RX stimulus

    task automatic send_rx(
        input logic [7:0] value,
        input logic [1:0] mode,
        input logic stops,
        input logic bad_parity
    );

        @(negedge clk);

        rx_parity_mode = mode;
        rx_two_stop_bits = stops;

        rx_serial = 0;

        #(BIT_PERIOD);

        for (int i = 0; i < 8; i++) begin

            rx_serial = value[i];

            #(BIT_PERIOD);

        end

        if (mode == 1 || mode == 2) begin

            rx_serial =
                parity_model(value,mode) ^ bad_parity;

            #(BIT_PERIOD);

        end

        rx_serial = 1;

        #(BIT_PERIOD);

        if (stops)
            #(BIT_PERIOD);

    endtask

    task automatic pass_case(input string name);

        passed++;

        $display("TEST %0d PASS: %s",passed,name);

    endtask


    localparam int TOTAL = 256;
    localparam int BURST = 16;

    logic [7:0] tx_values [0:TOTAL-1];
    logic [7:0] rx_values [0:TOTAL-1];

    logic [1:0] tx_modes [0:TOTAL-1];
    logic [1:0] rx_modes [0:TOTAL-1];

    logic tx_stops [0:TOTAL-1];
    logic rx_stops [0:TOTAL-1];

    int tx_formats [0:TOTAL-1];
    int rx_formats [0:TOTAL-1];

    int unsigned rng = 32'h72AB19EF;

    bit [35:0] format_cross_seen = 0;

    int verified_tx = 0;
    int verified_rx = 0;
    int verified_bursts = 0;

    int rx_stall_cycles = 0;

    function automatic int unsigned next_random();

        rng = rng ^ (rng << 13);
        rng = rng ^ (rng >> 17);
        rng = rng ^ (rng << 5);

        return rng;

    endfunction

    covergroup duplex_format_cg
        with function sample(int tf, int rf);

        option.per_instance = 1;

        tx_format: coverpoint tf {
            bins formats[] = {[0:5]};
        }

        rx_format: coverpoint rf {
            bins formats[] = {[0:5]};
        }

        format_cross: cross tx_format, rx_format;

    endgroup

    duplex_format_cg format_cov = new();

    always @(posedge clk) begin

        if (rst_n && rx_valid && !rx_ready)

            rx_stall_cycles++;

    end

    initial begin

        int unsigned random_word;

        int base;
        int base_tx;
        int base_done;

        int idx;
        int delay_cycles;

        $display("====================================");
        $display("BUFFERED UART RANDOMIZED REGRESSION");
        $display("SEED: 72AB19EF");
        $display("====================================");

        // Precompute stimulus to avoid nested
        // random function calls in task arguments.

        for (int i = 0; i < TOTAL; i++) begin

            random_word = next_random();

            tx_values[i] = random_word[7:0];

            random_word = next_random();

            rx_values[i] = random_word[7:0];

            // Guarantee all 36 format combinations.
            // Remaining combinations are randomized.

            if (i < 36) begin

                tx_formats[i] = i / 6;
                rx_formats[i] = i % 6;

            end else begin

                random_word = next_random();

                tx_formats[i] = random_word % 6;

                random_word = next_random();

                rx_formats[i] = random_word % 6;

            end

            tx_modes[i] = 2'(tx_formats[i] / 2);
            tx_stops[i] = 1'(tx_formats[i] % 2);

            rx_modes[i] = 2'(rx_formats[i] / 2);
            rx_stops[i] = 1'(rx_formats[i] % 2);

        end

        reset_dut();

        for (int b = 0; b < TOTAL/BURST; b++) begin

            base = rx_received;
            base_tx = tx_accepted;
            base_done = tx_completed;

            @(negedge clk);

            rx_ready = 0;

            // Independent TX and RX traffic.

            fork

                begin

                    for (int j = 0; j < BURST; j++) begin

                        send_tx(
                            tx_values[b*BURST+j],
                            tx_modes[b*BURST+j],
                            tx_stops[b*BURST+j]
                        );

                    end

                end

                begin

                    for (int j = 0; j < BURST; j++) begin

                        expect_tx(
                            tx_values[b*BURST+j],
                            tx_modes[b*BURST+j],
                            tx_stops[b*BURST+j]
                        );

                    end

                end

                begin

                    for (int j = 0; j < BURST; j++) begin

                        send_rx(
                            rx_values[b*BURST+j],
                            rx_modes[b*BURST+j],
                            rx_stops[b*BURST+j],
                            0
                        );

                    end

                end

            join

            wait (!tx_busy);

            repeat (5) @(negedge clk);

            if (tx_accepted-base_tx != BURST ||
                tx_completed-base_done != BURST ||
                tx_fifo_empty !== 1'b1)

                $fatal(1, "RANDOM TX ACCOUNTING FAILED");

            if (rx_fifo_count !== BURST ||
                rx_fifo_full !== 1'b1 ||
                rx_fifo_almost_full !== 1'b1 ||
                rx_pending !== 1'b0)

                $fatal(1, "RANDOM RX BURST FILL FAILED");

            verified_tx += BURST;

            // Consume each byte with randomized
            // host backpressure between transfers.

            for (int j = 0; j < BURST; j++) begin

                random_word = next_random();

                delay_cycles = 1 + (random_word % 32);

                repeat (delay_cycles) @(negedge clk);

                rx_ready = 1;

                do begin

                    @(posedge clk);

                end while (rx_valid !== 1'b1);

                @(negedge clk);

                rx_ready = 0;

                idx = b*BURST+j;

                if (rx_received != base+j+1)

                    $fatal(1, "RANDOM RX ACCOUNTING FAILED");

                if (received[base+j] !== rx_values[idx])

                    $fatal(1,
                        "RANDOM RX DATA ERROR INDEX=%0d EXPECTED=%h ACTUAL=%h",
                        idx,rx_values[idx],received[base+j]);

                verified_rx++;

                // Sample only successfully verified
                // TX/RX scenario combinations.

                format_cov.sample(
                    tx_formats[idx],
                    rx_formats[idx]
                );

                format_cross_seen[
                    tx_formats[idx]*6+rx_formats[idx]
                ] = 1'b1;

            end

            if (rx_fifo_empty !== 1'b1 ||
                rx_fifo_count !== 0 ||
                rx_fifo_almost_empty !== 1'b1)

                $fatal(1, "RANDOM RX DRAIN FAILED");

            verified_bursts++;

            $display(
                "RANDOM BURST %0d / %0d PASS",
                verified_bursts,TOTAL/BURST
            );

        end

        repeat (5) @(negedge clk);

        if (verified_tx != TOTAL ||
            verified_rx != TOTAL ||
            verified_bursts != TOTAL/BURST ||
            tx_accepted != TOTAL ||
            tx_completed != TOTAL ||
            rx_received != TOTAL)

            $fatal(1, "FINAL RANDOM ACCOUNTING FAILED");

        if (format_cross_seen !== {36{1'b1}})

            $fatal(1, "FORMAT CROSS INCOMPLETE");

        if (format_cov.get_inst_coverage() < 99.999)

            $fatal(1, "FUNCTIONAL COVERAGE INCOMPLETE");

        if (parity_errors != 0 ||
            framing_errors != 0 ||
            overrun_errors != 0 ||
            false_starts != 0)

            $fatal(1, "UNEXPECTED UART PROTOCOL ERROR");

        if (duplex_cycles == 0 ||
            rx_stall_cycles == 0)

            $fatal(1, "REQUIRED TRAFFIC NOT OBSERVED");

        $display("====================================");
        $display("RANDOMIZED UART FINAL SUMMARY");
        $display("TX verified: %0d / 256",verified_tx);
        $display("RX verified: %0d / 256",verified_rx);

        $display("Verified bursts: %0d / 16",
            verified_bursts);

        $display("Format cross bins: %0d / 36",
            $countones(format_cross_seen));

        $display("Format functional coverage: %0.2f%%",
            format_cov.get_inst_coverage());

        $display("TX accepted: %0d",tx_accepted);
        $display("TX completed: %0d",tx_completed);
        $display("RX consumed: %0d",rx_received);

        $display("RX stall cycles: %0d",rx_stall_cycles);
        $display("Duplex overlap cycles: %0d",duplex_cycles);

        $display("Parity errors: %0d",parity_errors);
        $display("Framing errors: %0d",framing_errors);
        $display("Overrun errors: %0d",overrun_errors);
        $display("False starts: %0d",false_starts);

        $display("BUFFERED UART RANDOM REGRESSION: PASS");
        $display("====================================");

        $finish;

    end

    initial begin

        #100000000;

        $fatal(1, "RANDOM REGRESSION TIMEOUT");

    end

endmodule

