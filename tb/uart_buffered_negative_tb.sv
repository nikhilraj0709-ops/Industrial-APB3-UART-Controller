`timescale 1ns / 1ps

module buffered_negative_case #(
    parameter int TEST_ID = 1
)(
    output logic done = 0
);

    localparam int DEPTH = 16;

    logic clk = 0;
    logic rst_n = 0;

    always #5 clk = ~clk;

    logic [7:0] tx_data = 0;
    logic [7:0] rx_data = 0;

    logic tx_valid = 0;
    logic tx_ready = 1;

    logic rx_valid = 0;
    logic rx_ready = 0;

    logic [1:0] tx_parity_mode = 0;
    logic tx_two_stop_bits = 0;

    logic [4:0] tx_fifo_count = 0;
    logic [4:0] rx_fifo_count = 0;

    logic tx_fifo_empty = 1;
    logic rx_fifo_empty = 1;

    logic tx_busy = 0;
    logic tx_done = 0;

    logic fifo_internal_error = 0;

    logic parity_error = 0;
    logic framing_error = 0;
    logic overrun_error = 0;
    logic false_start = 0;
    logic rx_error = 0;

generate if (TEST_ID == 1) begin : checker_1
A01_RX_STABILITY: assert property (
        @(posedge clk) disable iff (!rst_n)
        rx_valid && !rx_ready
        |=> rx_valid && $stable(rx_data)
    ) else $error("A01: RX backpressure stability");
end endgenerate

generate if (TEST_ID == 2) begin : checker_2
A02_TX_COUNT: assert property (
        @(posedge clk) disable iff (!rst_n)
        tx_fifo_count <= DEPTH
    ) else $error("A02: TX FIFO count invalid");
end endgenerate

generate if (TEST_ID == 3) begin : checker_3
A03_RX_COUNT: assert property (
        @(posedge clk) disable iff (!rst_n)
        rx_fifo_count <= DEPTH
    ) else $error("A03: RX FIFO count invalid");
end endgenerate

generate if (TEST_ID == 4) begin : checker_4
A04_INTERNAL_ERROR: assert property (
        @(posedge clk) disable iff (!rst_n)
        !fifo_internal_error
    ) else $error("A04: FIFO handshake failure");
end endgenerate

generate if (TEST_ID == 5) begin : checker_5
A05_BUSY: assert property (
        @(posedge clk) disable iff (!rst_n)
        !tx_fifo_empty |-> tx_busy
    ) else $error("A05: Queued TX not busy");
end endgenerate

generate if (TEST_ID == 6) begin : checker_6
A06_TX_DONE: assert property (
        @(posedge clk) disable iff (!rst_n)
        tx_done |=> !tx_done
    ) else $error("A06: TX done held");
end endgenerate

generate if (TEST_ID == 7) begin : checker_7
A07_TX_HOST_STABILITY: assert property (
        @(posedge clk) disable iff (!rst_n)
        tx_valid && !tx_ready
        |=> tx_valid &&
        $stable({tx_data,tx_parity_mode,tx_two_stop_bits})
    ) else $error("A07: Host changed stalled TX");
end endgenerate

generate if (TEST_ID == 8) begin : checker_8
A08_ERROR_SUMMARY: assert property (
        @(posedge clk) disable iff (!rst_n)
        rx_error ==
        (parity_error || framing_error ||
         overrun_error || false_start)
    ) else $error("A08: RX error summary mismatch");
end endgenerate

generate if (TEST_ID == 9) begin : checker_9
A09_RX_VALID: assert property (
        @(posedge clk) disable iff (!rst_n)
        rx_valid == !rx_fifo_empty
    ) else $error("A09: RX valid mismatch");
end endgenerate

    task automatic safe_values;

        tx_data = 0;
        rx_data = 0;

        tx_valid = 0;
        tx_ready = 1;

        rx_valid = 0;
        rx_ready = 0;

        tx_parity_mode = 0;
        tx_two_stop_bits = 0;

        tx_fifo_count = 0;
        rx_fifo_count = 0;

        tx_fifo_empty = 1;
        rx_fifo_empty = 1;

        tx_busy = 0;
        tx_done = 0;

        fifo_internal_error = 0;

        parity_error = 0;
        framing_error = 0;
        overrun_error = 0;
        false_start = 0;
        rx_error = 0;

    endtask

    initial begin

        safe_values();

        repeat (3) @(negedge clk);

        rst_n = 1;

        repeat (2) @(negedge clk);

        case (TEST_ID)

            1: begin

                rx_valid = 1;
                rx_ready = 0;
                rx_data = 8'hA5;

                @(negedge clk);

                rx_data = 8'h5A;
                rx_ready = 1;

                @(negedge clk);

            end

            2: begin

                tx_fifo_count = 17;

                @(negedge clk);

            end

            3: begin

                rx_fifo_count = 17;

                @(negedge clk);

            end

            4: begin

                fifo_internal_error = 1;

                @(negedge clk);

            end

            5: begin

                tx_fifo_empty = 0;
                tx_busy = 0;

                @(negedge clk);

            end

            6: begin

                tx_done = 1;

                repeat (2) @(negedge clk);

                tx_done = 0;

            end

            7: begin

                tx_valid = 1;
                tx_ready = 0;

                tx_data = 8'hA5;
                tx_parity_mode = 1;
                tx_two_stop_bits = 0;

                @(negedge clk);

                tx_data = 8'h5A;
                tx_parity_mode = 2;
                tx_two_stop_bits = 1;
                tx_ready = 1;

                @(negedge clk);

            end

            8: begin

                parity_error = 1;
                rx_error = 0;

                @(negedge clk);

            end

            9: begin

                rx_fifo_empty = 0;
                rx_valid = 0;

                @(negedge clk);

            end

            default:
                $fatal(1, "INVALID TEST ID");

        endcase

        safe_values();

        repeat (4) @(negedge clk);

        $display(
            "NEGATIVE SCENARIO COMPLETED: A%02d",
            TEST_ID
        );

        done = 1;

    end

endmodule


module uart_buffered_negative_tb;

    wire [8:0] done;

    generate

        for (genvar i = 0; i < 9; i++) begin : g_test

            buffered_negative_case #(
                .TEST_ID(i+1)
            ) checker_inst (
                .done(done[i])
            );

        end

    endgenerate

    initial begin

        $display("BUFFERED UART NEGATIVE ASSERTION VERIFICATION");

        wait (&done);

        $display("NEGATIVE SCENARIOS EXECUTED: 9 / 9");

        $display("EXPECTED ASSERTION LOG AUDIT REQUIRED");

        $finish;

    end

    initial begin

        #10000;

        $fatal(1, "NEGATIVE TEST TIMEOUT");

    end

endmodule
