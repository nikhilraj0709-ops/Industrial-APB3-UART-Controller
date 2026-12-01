`timescale 1ns / 1ps

module buffered_advanced_case #(
    parameter int DEPTH = 16,
    parameter int TX_AF = DEPTH-1,
    parameter int TX_AE = 1,
    parameter int RX_AF = DEPTH-1,
    parameter int RX_AE = 1
)(
    output logic done = 0
);

    localparam int CW = $clog2(DEPTH+1);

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

    logic [CW-1:0] tx_fifo_count;

    logic rx_fifo_full;
    logic rx_fifo_empty;
    logic rx_fifo_almost_full;
    logic rx_fifo_almost_empty;

    logic [CW-1:0] rx_fifo_count;

    logic tx_backpressure;
    logic rx_pending;
    logic fifo_internal_error;

        uart_buffered #(
        .TX_FIFO_DEPTH(DEPTH),
        .RX_FIFO_DEPTH(DEPTH),

        .TX_AF_LEVEL(TX_AF),
        .TX_AE_LEVEL(TX_AE),

        .RX_AF_LEVEL(RX_AF),
        .RX_AE_LEVEL(RX_AE)
    ) dut (.*);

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


    // Independent FIFO memory transition audit.

    localparam int MEM_BITS = 19*DEPTH;

    wire [MEM_BITS-1:0] observed;

    logic [MEM_BITS-1:0] previous = 'x;

    bit [MEM_BITS-1:0] rise_seen = '0;
    bit [MEM_BITS-1:0] fall_seen = '0;

    bit audit_enable = 0;

    int threshold_checks = 0;

    generate

        for (genvar a = 0; a < DEPTH; a++) begin : g_mem

            assign observed[19*a +: 11] =
                dut.u_tx_fifo.mem[a];

            assign observed[19*a+11 +: 8] =
                dut.u_rx_fifo.mem[a];

        end

    endgenerate

    always @(negedge clk) begin

        #1;

        if (rst_n) begin

            if (tx_fifo_full !== (tx_fifo_count == DEPTH) ||
                tx_fifo_empty !== (tx_fifo_count == 0) ||
                tx_fifo_almost_full !== (tx_fifo_count >= TX_AF) ||
                tx_fifo_almost_empty !== (tx_fifo_count <= TX_AE) ||
                rx_fifo_full !== (rx_fifo_count == DEPTH) ||
                rx_fifo_empty !== (rx_fifo_count == 0) ||
                rx_fifo_almost_full !== (rx_fifo_count >= RX_AF) ||
                rx_fifo_almost_empty !== (rx_fifo_count <= RX_AE))

                $fatal(1, "THRESHOLD STATUS MISMATCH");

            threshold_checks++;

            if (audit_enable) begin

                for (int k = 0; k < MEM_BITS; k++) begin

                    if (previous[k] === 1'b0 &&
                        observed[k] === 1'b1)

                        rise_seen[k] = 1'b1;

                    if (previous[k] === 1'b1 &&
                        observed[k] === 1'b0)

                        fall_seen[k] = 1'b1;

                end

                previous = observed;

            end

        end

    end

    // Independent invalid stop-bit stimulus.

    task automatic send_bad_stop;

        @(negedge clk);

        rx_parity_mode = 0;
        rx_two_stop_bits = 0;

        // Start + eight zero data bits + bad stop.
        rx_serial = 0;

        #(10.0*BIT_PERIOD);

        rx_serial = 1;

        #(2.0*BIT_PERIOD);

    endtask

    task automatic send_false_start;

        @(negedge clk);

        rx_parity_mode = 0;
        rx_two_stop_bits = 0;

        rx_serial = 0;

        #(BIT_PERIOD/4.0);

        rx_serial = 1;

        #(2.0*BIT_PERIOD);

    endtask

    initial begin

        int base;
        int base_tx;
        int base_done;

        logic [7:0] value;
        logic [1:0] mode;
        logic stops;

        $display(
            "ADVANCED CONFIGURATION: DEPTH=%0d",
            DEPTH
        );

        reset_dut();

        audit_enable = 1;

        // Write all zeros, all ones, then all zeros
        // into every TX and RX FIFO memory address.
        //
        // Reserved parity mode 11 is expected
        // to operate as no parity.

        for (int round = 0; round < 3; round++) begin

            if (round == 1) begin

                value = 8'hFF;
                mode = 2'b11;
                stops = 1'b1;

            end else begin

                value = 8'h00;
                mode = 2'b00;
                stops = 1'b0;

            end

            base = rx_received;
            base_tx = tx_accepted;
            base_done = tx_completed;

            @(negedge clk);

            rx_ready = 0;

            fork

                begin

                    for (int i = 0; i < DEPTH; i++)

                        send_tx(value,mode,stops);

                end

                begin

                    for (int i = 0; i < DEPTH; i++)

                        expect_tx(value,mode,stops);

                end

                begin

                    for (int i = 0; i < DEPTH; i++)

                        send_rx(value,mode,stops,0);

                end

            join

            wait (!tx_busy);

            repeat (5) @(negedge clk);

            if (tx_accepted-base_tx != DEPTH ||
                tx_completed-base_done != DEPTH ||
                tx_fifo_empty !== 1'b1)

                $fatal(1, "TX MEMORY ROUND FAILED");

            if (rx_fifo_count !== DEPTH ||
                rx_fifo_full !== 1'b1 ||
                rx_pending !== 1'b0)

                $fatal(1, "RX MEMORY ROUND FILL FAILED");

            @(negedge clk);

            rx_ready = 1;

            wait (rx_received == base+DEPTH);

            @(negedge clk);

            rx_ready = 0;

            for (int i = 0; i < DEPTH; i++)

                if (received[base+i] !== value)

                    $fatal(1, "RX MEMORY ROUND DATA ERROR");

            if (rx_fifo_empty !== 1'b1)

                $fatal(1, "RX MEMORY ROUND DRAIN FAILED");

            $display(
                "DEPTH=%0d MEMORY ROUND=%0d PASS",
                DEPTH,round+1
            );

        end

        repeat (3) @(negedge clk);

        #2;

        audit_enable = 0;

        if (rise_seen !== {MEM_BITS{1'b1}} ||
            fall_seen !== {MEM_BITS{1'b1}})

            $fatal(1,
                "MEMORY TOGGLE AUDIT FAILED DEPTH=%0d RISE=%0d FALL=%0d",
                DEPTH,
                $countones(rise_seen),
                $countones(fall_seen)
            );

        $display(
            "DEPTH=%0d MEMORY RISE=%0d/%0d FALL=%0d/%0d",
            DEPTH,
            $countones(rise_seen),MEM_BITS,
            $countones(fall_seen),MEM_BITS
        );

        // Verify corrupted frame rejection.

        base = rx_received;

        send_bad_stop();

        repeat (5) @(negedge clk);

        if (framing_errors != 1 ||
            rx_received != base ||
            rx_fifo_empty !== 1'b1 ||
            rx_pending !== 1'b0)

            $fatal(1, "FRAMING ERROR REJECTION FAILED");

        $display(
            "DEPTH=%0d FRAMING ERROR REJECTION PASS",
            DEPTH
        );

        // Verify false start rejection.

        send_false_start();

        repeat (5) @(negedge clk);

        if (false_starts != 1 ||
            rx_received != base ||
            rx_fifo_empty !== 1'b1 ||
            rx_pending !== 1'b0)

            $fatal(1, "FALSE START REJECTION FAILED");

        $display(
            "DEPTH=%0d FALSE START REJECTION PASS",
            DEPTH
        );

        // Verify recovery using reserved parity
        // mode with one stop bit.

        base_tx = tx_accepted;
        base_done = tx_completed;

        @(negedge clk);

        rx_ready = 1;

        fork

            send_tx(8'hA5,2'b11,0);

            expect_tx(8'hA5,2'b11,0);

            send_rx(8'h5A,2'b11,0,0);

        join

        wait (!tx_busy && rx_received == base+1);

        repeat (5) @(negedge clk);

        if (received[base] !== 8'h5A ||
            tx_accepted-base_tx != 1 ||
            tx_completed-base_done != 1)

            $fatal(1, "POST ERROR RECOVERY FAILED");

        if (parity_errors != 0 ||
            overrun_errors != 0 ||
            framing_errors != 1 ||
            false_starts != 1)

            $fatal(1, "ADVANCED ERROR ACCOUNTING FAILED");

        if (tx_accepted != 3*DEPTH+1 ||
            tx_completed != 3*DEPTH+1 ||
            rx_received != 3*DEPTH+1)

            $fatal(1, "ADVANCED FRAME ACCOUNTING FAILED");

        $display(
            "DEPTH=%0d RESERVED PARITY RECOVERY PASS",
            DEPTH
        );

        $display(
            "DEPTH=%0d THRESHOLD CHECKS=%0d",
            DEPTH,threshold_checks
        );

        $display(
            "DEPTH=%0d TX VERIFIED=%0d RX VERIFIED=%0d",
            DEPTH,tx_completed,rx_received
        );

        $display(
            "DEPTH=%0d ADVANCED INTEGRATION PASS",
            DEPTH
        );

        done = 1;

    end

endmodule


module uart_buffered_advanced_tb;

    wire [1:0] done;

    buffered_advanced_case #(
        .DEPTH(16)
    ) default_case (
        .done(done[0])
    );

    buffered_advanced_case #(
        .DEPTH(3),

        .TX_AF(3),
        .TX_AE(0),

        .RX_AF(1),
        .RX_AE(2)

    ) custom_case (
        .done(done[1])
    );

    initial begin

        $display("BUFFERED UART ADVANCED REGRESSION");

        wait (&done);

        $display("====================================");
        $display("ADVANCED CONFIGURATIONS: 2 / 2");
        $display("FIFO MEMORY TRANSITIONS: 722 / 722");
        $display("VERIFIED TX FRAMES: 59");
        $display("VERIFIED RX FRAMES: 59");
        $display("FRAMING ERROR CASES: 2 / 2");
        $display("FALSE START CASES: 2 / 2");
        $display("RESERVED PARITY RECOVERY: 2 / 2");
        $display("BUFFERED UART ADVANCED TESTS: PASS");
        $display("====================================");

        $finish;

    end

    initial begin

        #20000000;

        $fatal(1, "ADVANCED INTEGRATION TIMEOUT");

    end

endmodule

