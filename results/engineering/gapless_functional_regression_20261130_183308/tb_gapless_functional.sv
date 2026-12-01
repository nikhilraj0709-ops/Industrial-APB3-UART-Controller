`timescale 1ns/1ps

module tb_gapless_functional;

    localparam integer BIT_NS = 1000;

    localparam integer EXHAUSTIVE = 1536;
    localparam integer TRANSITIONS = 72;
    localparam integer RANDOM_COUNT = 4096;

    localparam integer N =
        EXHAUSTIVE + TRANSITIONS + RANDOM_COUNT;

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

    logic [7:0] payload [0:N-1];
    integer fmt [0:N-1];

    integer divider = 0;

    integer accepted = 0;
    integer completed = 0;
    integer verified = 0;

    integer bit_checks = 0;
    integer gap_checks = 0;
    integer gap_errors = 0;
    integer data_errors = 0;
    integer parity_errors = 0;
    integer stop_errors = 0;
    integer handshake_errors = 0;

    integer format_hits [0:5];
    integer transition_hits [0:5][0:5];

    bit payload_hits [0:5][0:255];

    integer unique_payloads = 0;
    integer unique_transitions = 0;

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

    function automatic integer frame_bits(
        input integer f
    );

        return 10 +
               ((f >= 2) ? 1 : 0) +
               (f % 2);

    endfunction

    function automatic logic [1:0] get_parity(
        input integer f
    );

        case (f / 2)

            0: return 2'b00;
            1: return 2'b01;
            default: return 2'b10;

        endcase

    endfunction

    // Check accepted data and configuration
    // independently of serial monitoring.

    always @(posedge clk) begin

        if (rst_n) begin

            if (tx_valid && tx_ready) begin

                if (accepted >= N) begin

                    handshake_errors++;

                end else begin

                    if (
                        tx_data !== payload[accepted] ||
                        parity_mode !==
                            get_parity(fmt[accepted]) ||
                        two_stop_bits !==
                            (fmt[accepted] % 2 != 0)
                    )
                        handshake_errors++;

                end

                accepted++;

            end

            if (tx_done)
                completed++;

            if (completed > accepted)
                handshake_errors++;

        end

    end

    // Independent serial line checker.
    // Checks every data, parity and stop bit.

    initial begin : monitor

        integer k;
        integer b;

        logic [7:0] value;
        logic expected_parity;

        time previous_start;
        time current_start;

        wait (rst_n);

        previous_start = 0;

        for (k=0; k<N; k++) begin

            @(negedge tx_serial);

            current_start = $time;

            if (k > 0) begin

                gap_checks++;

                if (
                    current_start - previous_start !=
                    frame_bits(fmt[k-1]) * BIT_NS
                ) begin

                    gap_errors++;

                    if (gap_errors <= 5)
                        $display(
                            "GAP_ERROR FRAME=%0d",
                            k
                        );

                end

            end

            previous_start = current_start;

            #(BIT_NS/2);

            bit_checks++;

            if (tx_serial !== 1'b0)
                data_errors++;

            for (b=0; b<8; b++) begin

                #(BIT_NS);

                bit_checks++;

                value[b] = tx_serial;

            end

            if (value !== payload[k])
                data_errors++;

            if (fmt[k] >= 2) begin

                expected_parity =
                    (fmt[k] >= 4) ?
                    (~^payload[k]) :
                    (^payload[k]);

                #(BIT_NS);

                bit_checks++;

                if (
                    tx_serial !== expected_parity
                )
                    parity_errors++;

            end

            #(BIT_NS);

            bit_checks++;

            if (tx_serial !== 1'b1)
                stop_errors++;

            if ((fmt[k] % 2) != 0) begin

                #(BIT_NS);

                bit_checks++;

                if (tx_serial !== 1'b1)
                    stop_errors++;

            end

            if (
                value === payload[k]
            ) begin

                payload_hits[fmt[k]][value] = 1;

            end

            format_hits[fmt[k]]++;

            if (k > 0)

                transition_hits[
                    fmt[k-1]
                ][
                    fmt[k]
                ]++;

            verified++;

        end

    end

    initial begin : stimulus

        integer k;
        integer f;
        integer g;
        integer v;
        integer index;

        logic [31:0] prng;

        index = 0;

        prng = 32'h261130A5;

        for (f=0; f<6; f++) begin

            format_hits[f] = 0;

            for (g=0; g<6; g++)

                transition_hits[f][g] = 0;

            for (v=0; v<256; v++)

                payload_hits[f][v] = 0;

        end

        // Exhaustive payload matrix:
        // 6 formats x 256 unique byte values.

        for (f=0; f<6; f++) begin

            for (v=0; v<256; v++) begin

                payload[index] = 8'(v);
                fmt[index] = f;

                index++;

            end

        end

        // Explicitly exercise all 36
        // ordered format transitions.

        for (f=0; f<6; f++) begin

            for (g=0; g<6; g++) begin

                payload[index] = 8'h55;
                fmt[index] = f;
                index++;

                payload[index] = 8'hAA;
                fmt[index] = g;
                index++;

            end

        end

        // Deterministic pseudorandom
        // mixed-format traffic.

        for (
            k=0;
            k<RANDOM_COUNT;
            k++
        ) begin

            prng = prng ^ (prng << 13);
            prng = prng ^ (prng >> 17);
            prng = prng ^ (prng << 5);

            payload[index] = prng[7:0];

            fmt[index] = prng[15:8] % 6;

            index++;

        end

        if (index != N)
            $fatal(1,"STIMULUS SIZE ERROR");

        $display(
            "GAPLESS TX FUNCTIONAL REGRESSION"
        );

        $display("TARGET_FRAMES=%0d",N);

        repeat (20) @(negedge clk);

        rst_n = 1;

        repeat (5) @(negedge clk);

        // Keep tx_valid asserted continuously.
        // Advance only after accepted handshake.

        for (k=0; k<N; k++) begin

            tx_data = payload[k];

            parity_mode =
                get_parity(fmt[k]);

            two_stop_bits =
                (fmt[k] % 2) != 0;

            tx_valid = 1;

            do begin
                @(posedge clk);
            end while (!tx_ready);

            @(negedge clk);

        end

        tx_valid = 0;

        wait (completed == N);

        wait (verified == N);

        repeat (1500) @(negedge clk);

        if (
            tx_busy !== 1'b0 ||
            tx_serial !== 1'b1 ||
            tx_ready !== 1'b1
        )
            handshake_errors++;

        for (f=0; f<6; f++) begin

            for (v=0; v<256; v++) begin

                if (payload_hits[f][v])
                    unique_payloads++;

            end

            for (g=0; g<6; g++) begin

                if (transition_hits[f][g] > 0)
                    unique_transitions++;

            end

            $display(
                "FORMAT_%0d_FRAMES=%0d",
                f,
                format_hits[f]
            );

        end

        $display("");
        $display(
            "========================================"
        );

        $display(
            "GAPLESS FUNCTIONAL REGRESSION SUMMARY"
        );

        $display(
            "========================================"
        );

        $display(
            "ACCEPTED_FRAMES=%0d/%0d",
            accepted,N
        );

        $display(
            "COMPLETED_FRAMES=%0d/%0d",
            completed,N
        );

        $display(
            "VERIFIED_FRAMES=%0d/%0d",
            verified,N
        );

        $display(
            "EXHAUSTIVE_PAYLOAD_COVERAGE=%0d/1536",
            unique_payloads
        );

        $display(
            "FORMAT_TRANSITION_COVERAGE=%0d/36",
            unique_transitions
        );

        $display("SERIAL_BIT_CHECKS=%0d",bit_checks);

        $display(
            "GAP_CHECKS=%0d/%0d",
            gap_checks,N-1
        );

        $display("GAP_ERRORS=%0d",gap_errors);
        $display("DATA_ERRORS=%0d",data_errors);
        $display("PARITY_ERRORS=%0d",parity_errors);
        $display("STOP_ERRORS=%0d",stop_errors);

        $display(
            "HANDSHAKE_ERRORS=%0d",
            handshake_errors
        );

        if (
            accepted == N &&
            completed == N &&
            verified == N &&
            unique_payloads == 1536 &&
            unique_transitions == 36 &&
            gap_checks == N-1 &&
            gap_errors == 0 &&
            data_errors == 0 &&
            parity_errors == 0 &&
            stop_errors == 0 &&
            handshake_errors == 0
        ) begin

            $display(
                "GAPLESS_FUNCTIONAL_STATUS=PASS"
            );

        end else begin

            $display(
                "GAPLESS_FUNCTIONAL_STATUS=FAIL"
            );

            $fatal(
                1,
                "FUNCTIONAL REGRESSION FAILED"
            );

        end

        $display(
            "========================================"
        );

        $finish;

    end

    initial begin

        #100000000;

        $fatal(
            1,
            "REGRESSION WATCHDOG TIMEOUT"
        );

    end

endmodule
