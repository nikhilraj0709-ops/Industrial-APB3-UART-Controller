`timescale 1ns / 1ps

module uart_full_duplex_tb;

    localparam realtime BIT_NS = 1.0e9 / 115200.0;

    logic clk = 0;
    logic rst_n = 0;

    logic [1:0] tx_parity_mode = 0;
    logic [1:0] rx_parity_mode = 0;

    logic tx_two_stop_bits = 0;
    logic rx_two_stop_bits = 0;

    logic [7:0] tx_data = 0;
    logic tx_valid = 0;
    logic tx_ready;

    logic [7:0] rx_data;
    logic rx_valid;
    logic rx_ready = 1;

    logic tx_serial;
    wire rx_serial;

    logic external_rx = 1;
    logic loopback_en = 0;

    logic tx_busy;
    logic tx_done;
    logic rx_busy;

    logic parity_error;
    logic framing_error;
    logic overrun_error;
    logic false_start;

    logic uart_busy;
    logic rx_error;

    assign rx_serial =
        loopback_en ? tx_serial : external_rx;

    always #5 clk = ~clk;

    uart_full_duplex #(
        .CLK_FREQ_HZ(100_000_000),
        .BAUD_RATE(115_200)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),

        .tx_parity_mode(tx_parity_mode),
        .tx_two_stop_bits(tx_two_stop_bits),

        .rx_parity_mode(rx_parity_mode),
        .rx_two_stop_bits(rx_two_stop_bits),

        .tx_data(tx_data),
        .tx_valid(tx_valid),
        .tx_ready(tx_ready),

        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_ready(rx_ready),

        .tx_serial(tx_serial),
        .rx_serial(rx_serial),

        .tx_busy(tx_busy),
        .tx_done(tx_done),
        .rx_busy(rx_busy),

        .parity_error(parity_error),
        .framing_error(framing_error),
        .overrun_error(overrun_error),
        .false_start(false_start),

        .uart_busy(uart_busy),
        .rx_error(rx_error)
    );

    int loopback_passed = 0;
    int cross_passed = 0;
    int random_passed = 0;
    int protection_passed = 0;

    int received_count = 0;
    int tx_done_count = 0;
    int tx_accept_count = 0;

    int parity_count = 0;
    int framing_count = 0;
    int overrun_count = 0;
    int false_count = 0;

    int overlap_cycles = 0;

    logic [7:0] received [0:4095];

    bit [1535:0] loopback_mask = '0;
    bit [35:0] duplex_mask = '0;

    int unsigned rng = 32'h1A2B3C4D;

    // Independent transaction monitor

    always @(posedge clk) begin

        if (rst_n) begin

            if (tx_valid && tx_ready)
                tx_accept_count++;

            if (tx_done)
                tx_done_count++;

            if (rx_valid && rx_ready) begin

                if (received_count >= 4096)
                    $fatal(1, "RX scoreboard overflow");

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

            if (tx_busy && rx_busy)
                overlap_cycles++;

        end

    end

    function automatic int error_total();

        return parity_count + framing_count +
               overrun_count + false_count;

    endfunction

    // Reproducible pseudorandom generator

    function automatic int unsigned next_random();

        rng = rng ^ (rng << 13);
        rng = rng ^ (rng >> 17);
        rng = rng ^ (rng << 5);

        return rng;

    endfunction

    // Independent parity reference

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

    // Functional coverage: loopback

    covergroup cg_loopback with function sample(
        logic [7:0] value,
        logic [1:0] mode,
        bit stops
    );

        option.per_instance = 1;

        cp_data: coverpoint value {
            bins bytes[] = {[0:255]};
        }

        cp_parity: coverpoint mode {
            bins modes[] = {[0:2]};
        }

        cp_stop: coverpoint stops {
            bins stops[] = {[0:1]};
        }

        loopback_cross:
            cross cp_data, cp_parity, cp_stop;

    endgroup

    cg_loopback loop_cov = new();

    // Functional coverage: independent TX/RX formats

    covergroup cg_duplex with function sample(
        int tx_format,
        int rx_format
    );

        option.per_instance = 1;

        cp_tx: coverpoint tx_format {
            bins formats[] = {[0:5]};
        }

        cp_rx: coverpoint rx_format {
            bins formats[] = {[0:5]};
        }

        duplex_cross: cross cp_tx, cp_rx;

    endgroup

    cg_duplex duplex_cov = new();

    // Integration-level assertions

    A01_BUSY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            uart_busy == (tx_busy | rx_busy)
        )
        else $error("A01: Combined busy mismatch");

    A02_ERROR:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            rx_error == (
                parity_error | framing_error |
                overrun_error | false_start
            )
        )
        else $error("A02: Combined error mismatch");

    A03_TX_HANDSHAKE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            tx_ready == !tx_busy
        )
        else $error("A03: TX handshake mismatch");

    A04_RX_STABILITY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            rx_valid && !rx_ready
            |=> $stable(rx_data)
        )
        else $error("A04: RX data instability");

    A05_RX_VALID:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            rx_valid && !rx_ready |=> rx_valid
        )
        else $error("A05: Pending RX valid dropped");

    A06_DONE_PULSE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            tx_done |=> !tx_done
        )
        else $error("A06: TX done held");

    A07_ERROR_FLAGS:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            $onehot0({
                parity_error, framing_error,
                overrun_error, false_start
            })
        )
        else $error("A07: Multiple RX errors");

    A08_KNOWN:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            !$isunknown({
                tx_serial, tx_ready, tx_done,
                rx_data, rx_valid, uart_busy,
                rx_error, tx_busy, rx_busy
            })
        )
        else $error("A08: Unknown UART output");

    // Parallel TX driver

    task automatic send_tx(
        input logic [7:0] value
    );

        @(negedge clk);

        while (!tx_ready)
            @(negedge clk);

        tx_data = value;
        tx_valid = 1;

        @(posedge clk);
        #1;

        if (tx_busy !== 1'b1)
            $fatal(1, "TX acceptance failed");

        @(negedge clk);

        tx_valid = 0;

        wait (tx_done === 1'b1);

        @(negedge clk);

    endtask

    // Independent serial TX decoder.
    // Uses real bit timing, not DUT baud ticks.

    task automatic monitor_tx(
        input logic [7:0] expected,
        input logic [1:0] mode,
        input bit stops
    );

        logic [7:0] decoded;

        @(negedge tx_serial);

        #(BIT_NS * 0.5);

        if (tx_serial !== 1'b0)
            $fatal(1, "TX start bit failed");

        for (int i = 0; i < 8; i++) begin

            #(BIT_NS);
            decoded[i] = tx_serial;

        end

        if (decoded !== expected)

            $fatal(1,
                "TX data mismatch: expected=%02h actual=%02h",
                expected, decoded);

        if (mode == 1 || mode == 2) begin

            #(BIT_NS);

            if (tx_serial !==
                model_parity(expected, mode))

                $fatal(1, "TX parity mismatch");

        end

        #(BIT_NS);

        if (tx_serial !== 1'b1)
            $fatal(1, "TX first stop failed");

        if (stops) begin

            #(BIT_NS);

            if (tx_serial !== 1'b1)
                $fatal(1, "TX second stop failed");

        end

    endtask

    // Independent external RX stimulus

    task automatic drive_rx(
        input logic [7:0] value,
        input logic [1:0] mode,
        input bit stops,
        input bit corrupt_parity
    );

        @(negedge clk);

        external_rx = 0;

        #(BIT_NS);

        for (int i = 0; i < 8; i++) begin

            external_rx = value[i];

            #(BIT_NS);

        end

        if (mode == 1 || mode == 2) begin

            external_rx =
                model_parity(value, mode) ^
                corrupt_parity;

            #(BIT_NS);

        end

        external_rx = 1;

        #(BIT_NS);

        if (stops)
            #(BIT_NS);

    endtask

    // Exhaustive loopback verification

    task automatic test_loopback(
        input logic [7:0] value,
        input logic [1:0] mode,
        input bit stops
    );

        int old_rx;
        int old_done;
        int old_accept;
        int old_errors;
        int old_overlap;

        old_rx = received_count;
        old_done = tx_done_count;
        old_accept = tx_accept_count;
        old_errors = error_total();
        old_overlap = overlap_cycles;

        @(negedge clk);

        loopback_en = 1;

        tx_parity_mode = mode;
        rx_parity_mode = mode;

        tx_two_stop_bits = stops;
        rx_two_stop_bits = stops;

        fork

            send_tx(value);

            monitor_tx(value, mode, stops);

        join

        #(BIT_NS);

        if (received_count != old_rx + 1 ||
            received[old_rx] !== value ||
            tx_done_count != old_done + 1 ||
            tx_accept_count != old_accept + 1 ||
            error_total() != old_errors ||
            overlap_cycles <= old_overlap ||
            uart_busy !== 1'b0 ||
            rx_valid !== 1'b0)

            $fatal(1,
                "LOOPBACK FAILED: data=%02h mode=%0d stops=%0d",
                value, mode, stops+1);

        loopback_passed++;

        loopback_mask[
            (int'(mode)*2+int'(stops))*256+
            int'(value)
        ] = 1;

        loop_cov.sample(value, mode, stops);

    endtask

    // True independent full-duplex traffic

    task automatic test_duplex(
        input logic [7:0] outgoing,
        input logic [7:0] incoming,
        input int tf,
        input int rf,
        input bit corrupt_parity,
        input bit sample_cross
    );

        int old_rx;
        int old_done;
        int old_accept;
        int old_errors;
        int old_parity;
        int old_overlap;

        old_rx = received_count;
        old_done = tx_done_count;
        old_accept = tx_accept_count;
        old_errors = error_total();
        old_parity = parity_count;
        old_overlap = overlap_cycles;

        @(negedge clk);

        loopback_en = 0;

        tx_parity_mode = 2'(tf/2);
        tx_two_stop_bits = 1'(tf%2);

        rx_parity_mode = 2'(rf/2);
        rx_two_stop_bits = 1'(rf%2);

        fork

            send_tx(outgoing);

            monitor_tx(
                outgoing,
                2'(tf/2),
                1'(tf%2)
            );

            drive_rx(
                incoming,
                2'(rf/2),
                1'(rf%2),
                corrupt_parity
            );

        join

        #(BIT_NS);

        if (tx_done_count != old_done + 1 ||
            tx_accept_count != old_accept + 1 ||
            overlap_cycles <= old_overlap ||
            uart_busy !== 1'b0 ||
            rx_valid !== 1'b0)

            $fatal(1, "Full-duplex TX isolation failed");

        if (corrupt_parity) begin

            if (received_count != old_rx ||
                parity_count != old_parity + 1 ||
                error_total() != old_errors + 1)

                $fatal(1, "Parity isolation failed");

        end
        else begin

            if (received_count != old_rx + 1 ||
                received[old_rx] !== incoming ||
                error_total() != old_errors)

                $fatal(1, "Full-duplex RX mismatch");

        end

        if (sample_cross) begin

            duplex_mask[tf*6+rf] = 1;

            duplex_cov.sample(tf, rf);

            cross_passed++;

        end

    endtask

    // RX backpressure and overrun must not disturb TX

    task automatic test_overrun;

        int old_rx;
        int old_done;
        int old_errors;
        int old_overrun;
        int old_overlap;

        old_rx = received_count;
        old_done = tx_done_count;
        old_errors = error_total();
        old_overrun = overrun_count;
        old_overlap = overlap_cycles;

        @(negedge clk);

        loopback_en = 0;
        rx_ready = 0;

        tx_parity_mode = 1;
        tx_two_stop_bits = 1;

        rx_parity_mode = 1;
        rx_two_stop_bits = 1;

        drive_rx(8'hA5, 1, 1, 0);

        #(BIT_NS);

        if (!rx_valid || rx_data !== 8'hA5)
            $fatal(1, "Overrun precondition failed");

        fork

            send_tx(8'h96);

            monitor_tx(8'h96, 1, 1);

            drive_rx(8'h5A, 1, 1, 0);

        join

        #(BIT_NS);

        if (rx_valid !== 1'b1 ||
            rx_data !== 8'hA5 ||
            received_count != old_rx ||
            tx_done_count != old_done + 1 ||
            overrun_count != old_overrun + 1 ||
            error_total() != old_errors + 1 ||
            overlap_cycles <= old_overlap)

            $fatal(1, "Overrun isolation failed");

        @(negedge clk);

        rx_ready = 1;

        repeat (5) @(negedge clk);
        #1;

        if (received_count != old_rx + 1 ||
            received[old_rx] !== 8'hA5 ||
            rx_valid !== 1'b0)

            $fatal(1, "Overrun recovery failed");

        protection_passed++;

        $display("RX OVERRUN TX ISOLATION: PASS");

    endtask

    // Reset while TX and RX are simultaneously active

    task automatic test_duplex_reset;

        int old_rx;
        int old_done;
        int old_errors;

        old_rx = received_count;
        old_done = tx_done_count;
        old_errors = error_total();

        @(negedge clk);

        loopback_en = 0;

        tx_parity_mode = 2;
        rx_parity_mode = 2;

        tx_two_stop_bits = 1;
        rx_two_stop_bits = 1;

        tx_data = 8'hA5;
        tx_valid = 1;
        external_rx = 0;

        @(posedge clk);
        #1;

        @(negedge clk);

        tx_valid = 0;

        #(BIT_NS * 2.0);

        @(negedge clk);

        if (tx_busy !== 1'b1 ||
            rx_busy !== 1'b1)

            $fatal(1, "Reset overlap precondition failed");

        rst_n = 0;
        external_rx = 1;

        repeat (5) @(negedge clk);
        #1;

        if (uart_busy !== 1'b0 ||
            tx_ready !== 1'b1 ||
            tx_serial !== 1'b1 ||
            tx_done !== 1'b0 ||
            rx_valid !== 1'b0 ||
            rx_error !== 1'b0 ||
            rx_data !== 8'h00 ||
            received_count != old_rx ||
            tx_done_count != old_done ||
            error_total() != old_errors)

            $fatal(1, "Full-duplex reset failed");

        @(negedge clk);

        rst_n = 1;

        #(BIT_NS);

        test_duplex(
            8'hC3, 8'h69,
            3, 5, 0, 0
        );

        protection_passed++;

        $display("FULL-DUPLEX RESET RECOVERY: PASS");

    endtask

    // Main regression sequence

    initial begin

        int tf;
        int rf;

        logic [7:0] outgoing;
        logic [7:0] incoming;

        $display("====================================");
        $display("FULL-DUPLEX UART VERIFICATION");
        $display("====================================");

        repeat (5) @(negedge clk);
        #1;

        rst_n = 1;

        // Phase 1: exhaustive loopback

        for (int p = 0; p < 3; p++) begin

            for (int s = 0; s < 2; s++) begin

                for (int d = 0; d < 256; d++)

                    test_loopback(
                        8'(d), 2'(p), 1'(s)
                    );

                $display(
                    "LOOPBACK FORMAT PASS: MODE=%0d STOPS=%0d",
                    p, s+1
                );

            end

        end

        // Phase 2: all 36 TX/RX format combinations

        for (int t = 0; t < 6; t++)

            for (int r = 0; r < 6; r++)

                test_duplex(
                    8'hA5, 8'h5A,
                    t, r, 0, 1
                );

        $display("INDEPENDENT FORMAT CROSS: PASS");

        // Phase 3: reproducible random traffic

        for (int i = 0; i < 256; i++) begin

            tf = int'(next_random() % 6);
            rf = int'(next_random() % 6);

            outgoing = 8'(next_random());
            incoming = 8'(next_random());

            test_duplex(
                outgoing, incoming,
                tf, rf, 0, 0
            );

            random_passed++;

        end

        $display("RANDOM FULL-DUPLEX TRAFFIC: PASS");

        // Phase 4: parity error isolation

        test_duplex(
            8'h96, 8'hA5,
            5, 3, 1, 0
        );

        protection_passed++;

        $display("RX PARITY TX ISOLATION: PASS");

        // Phase 5: overrun isolation

        test_overrun();

        // Phase 6: simultaneous reset

        test_duplex_reset();

        // Final evidence

        $display("====================================");
        $display("FULL-DUPLEX FINAL SUMMARY");
        $display("====================================");

        $display("Loopback cases: %0d / 1536",
                 loopback_passed);

        $display("Loopback cross bins: %0d / 1536",
                 $countones(loopback_mask));

        $display("Independent format cases: %0d / 36",
                 cross_passed);

        $display("Duplex cross bins: %0d / 36",
                 $countones(duplex_mask));

        $display("Random duplex cases: %0d / 256",
                 random_passed);

        $display("Protection cases: %0d / 3",
                 protection_passed);

        $display("TX accepted frames: %0d",
                 tx_accept_count);

        $display("TX completed frames: %0d",
                 tx_done_count);

        $display("RX received frames: %0d",
                 received_count);

        $display("Simultaneous busy cycles: %0d",
                 overlap_cycles);

        $display("Expected parity errors: %0d",
                 parity_count);

        $display("Expected overrun errors: %0d",
                 overrun_count);

        $display("Framing errors: %0d",
                 framing_count);

        $display("False starts: %0d",
                 false_count);

        $display("Loopback coverage: %0.2f%%",
                 loop_cov.get_inst_coverage());

        $display("Duplex coverage: %0.2f%%",
                 duplex_cov.get_inst_coverage());

        if (loopback_passed == 1536 &&
            cross_passed == 36 &&
            random_passed == 256 &&
            protection_passed == 3 &&
            $countones(loopback_mask) == 1536 &&
            $countones(duplex_mask) == 36 &&
            tx_accept_count == 1832 &&
            tx_done_count == 1831 &&
            received_count == 1830 &&
            parity_count == 1 &&
            overrun_count == 1 &&
            framing_count == 0 &&
            false_count == 0 &&
            overlap_cycles > 0)

            $display("FULL-DUPLEX UART: PASS");

        else

            $fatal(1, "FULL-DUPLEX UART: FAIL");

        $finish;

    end

    initial begin

        #300_000_000;

        $fatal(1, "FULL-DUPLEX VERIFICATION TIMEOUT");

    end

endmodule
