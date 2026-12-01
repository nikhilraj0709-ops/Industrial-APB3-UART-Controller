`timescale 1ns / 1ps

module uart_buffered_tb;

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

    initial begin

        int base;
        int base_tx;
        int base_done;
        int base_error;

        $display("BUFFERED UART INTEGRATION REGRESSION");

        reset_dut();

        pass_case("Initial reset");

        // Test 2:
        // TX burst, queue saturation, ordering,
        // changing configuration per entry.

        base_tx = tx_accepted;
        base_done = tx_completed;

        fork

            begin

                for (int i = 0; i < 32; i++)

                    send_tx(
                        8'(i+32),
                        2'(i%3),
                        1'(i%2)
                    );

            end

            begin

                for (int i = 0; i < 32; i++)

                    expect_tx(
                        8'(i+32),
                        2'(i%3),
                        1'(i%2)
                    );

            end

        join

        wait (!tx_busy);

        repeat (3) @(negedge clk);

        if (tx_accepted-base_tx != 32 ||
            tx_completed-base_done != 32 ||
            !tx_fifo_empty ||
            backpressure_cycles == 0 ||
            tx_full_swaps == 0)

            $fatal(1, "TX BURST ACCOUNTING FAILED");

        pass_case("TX burst and per-entry configuration");

        // Test 3:
        // Fill RX FIFO without consuming.

        base = rx_received;

        for (int i = 0; i < DEPTH; i++)

            send_rx(8'(i+64),0,0,0);

        repeat (10) @(negedge clk);

        if (rx_fifo_count !== DEPTH ||
            rx_fifo_full !== 1 ||
            rx_fifo_almost_full !== 1)

            $fatal(1, "RX FIFO FULL FAILED");

        pass_case("RX FIFO full and threshold status");

        // Test 4:
        // Extra elastic byte in receiver.

        send_rx(8'hC3,0,0,0);

        repeat (10) @(negedge clk);

        if (rx_pending !== 1 ||
            rx_fifo_count !== DEPTH ||
            overrun_errors != 0)

            $fatal(1, "RX ELASTIC SLOT FAILED");

        pass_case("RX additional pending byte");

        // Test 5:
        // Overflow of total RX capacity.

        base_error = overrun_errors;

        send_rx(8'hE7,0,0,0);

        repeat (10) @(negedge clk);

        if (overrun_errors-base_error != 1 ||
            rx_fifo_count !== DEPTH ||
            rx_pending !== 1)

            $fatal(1, "RX OVERRUN DETECTION FAILED");

        pass_case("RX overrun protection");

        // Test 6:
        // Read FIFO and pending byte in order.

        @(negedge clk);

        rx_ready = 1;

        wait (rx_received == base+17);

        @(negedge clk);

        rx_ready = 0;

        for (int i = 0; i < DEPTH; i++)

            if (received[base+i] !== 8'(i+64))

                $fatal(1, "RX FIFO ORDER ERROR");

        if (received[base+16] !== 8'hC3 ||
            rx_full_swaps == 0 ||
            !rx_fifo_empty ||
            rx_pending)

            $fatal(1, "RX PENDING DRAIN FAILED");

        pass_case("RX ordering and full consume/refill");

        // Test 7:
        // Independent full-duplex traffic.

        base = rx_received;
        base_tx = tx_accepted;
        base_done = tx_completed;

        @(negedge clk);

        rx_ready = 1;

        fork

            begin

                for (int i = 0; i < 24; i++)

                    send_tx(8'(i+96),2'(i%3),1'(i%2));

            end

            begin

                for (int i = 0; i < 24; i++)

                    expect_tx(8'(i+96),2'(i%3),1'(i%2));

            end

            begin

                for (int i = 0; i < 24; i++)

                    send_rx(8'(i+160),2'(i%3),1'(i%2),0);

            end

        join

        wait (!tx_busy && rx_received == base+24);

        repeat (4) @(negedge clk);

        for (int i = 0; i < 24; i++)

            if (received[base+i] !== 8'(i+160))

                $fatal(1, "DUPLEX RX ORDER ERROR");

        if (duplex_cycles == 0 ||
            tx_accepted-base_tx != 24 ||
            tx_completed-base_done != 24)

            $fatal(1, "DUPLEX ACCOUNTING ERROR");

        pass_case("Independent full-duplex traffic");

        // Test 8:
        // Corrupted parity frame discarded.

        base = rx_received;
        base_error = parity_errors;

        send_rx(8'hA5,1,0,1);

        repeat (10) @(negedge clk);

        if (parity_errors-base_error != 1 ||
            rx_received != base ||
            !rx_fifo_empty)

            $fatal(1, "PARITY DISCARD FAILED");

        send_rx(8'h5A,1,0,0);

        wait (rx_received == base+1);

        @(negedge clk);

        if (received[base] !== 8'h5A)
            $fatal(1, "PARITY RECOVERY FAILED");

        pass_case("RX parity rejection and recovery");

        // Test 9:
        // Reset with queued TX and unread RX.

        @(negedge clk);

        rx_ready = 0;

        send_rx(8'hB7,0,0,0);

        send_tx(8'hAA,0,0);
        send_tx(8'h55,1,1);
        send_tx(8'hCC,2,0);

        if (!tx_busy ||
            tx_fifo_empty ||
            rx_fifo_empty)

            $fatal(1, "RESET PRECONDITION FAILED");

        reset_dut();

        pass_case("Reset flush during active traffic");

        // Test 10:
        // Recovery after reset.

        base = rx_received;

        @(negedge clk);

        rx_ready = 1;

        fork

            send_tx(8'h69,2,1);

            expect_tx(8'h69,2,1);

            send_rx(8'h96,1,1,0);

        join

        wait (!tx_busy && rx_received == base+1);

        repeat (5) @(negedge clk);

        if (received[base] !== 8'h96)
            $fatal(1, "POST RESET RX ERROR");

        if (parity_errors != 1 ||
            overrun_errors != 1 ||
            framing_errors != 0 ||
            false_starts != 0)

            $fatal(1, "FINAL ERROR ACCOUNTING FAILED");

        pass_case("Post reset communication recovery");

        $display("====================================");

        $display("BUFFERED UART FINAL SUMMARY");

        $display("Directed cases: %0d / 10",passed);

        $display("TX accepted: %0d",tx_accepted);
        $display("TX completed: %0d",tx_completed);
        $display("RX consumed: %0d",rx_received);

        $display("TX backpressure cycles: %0d",
            backpressure_cycles);

        $display("TX full swaps: %0d",tx_full_swaps);
        $display("RX full swaps: %0d",rx_full_swaps);

        $display("Duplex overlap cycles: %0d",
            duplex_cycles);

        $display("Expected parity errors: %0d",
            parity_errors);

        $display("Expected overrun errors: %0d",
            overrun_errors);

        $display("Framing errors: %0d",framing_errors);
        $display("False starts: %0d",false_starts);

        if (passed != 10)
            $fatal(1, "INCOMPLETE REGRESSION");

        $display("BUFFERED UART DIRECTED TESTS: PASS");

        $display("====================================");

        $finish;

    end

    initial begin

        #20000000;

        $fatal(1, "BUFFERED UART TIMEOUT");

    end

endmodule
