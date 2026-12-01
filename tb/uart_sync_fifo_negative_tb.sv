`timescale 1ns / 1ps

module fifo_negative_case #(
    parameter int TEST_ID = 1
)(
    output logic done = 0
);

    localparam int DEPTH = 16;

    logic clk = 0;
    logic rst_n = 0;

    always #5 clk = ~clk;

    logic [4:0] count = 0;
    logic [7:0] rd_data = 0;

    logic full = 0;
    logic empty = 1;

    logic almost_full = 0;
    logic almost_empty = 1;

    logic wr_en = 0;
    logic rd_en = 0;

    logic wr_ready = 1;
    logic rd_valid = 0;

    logic overflow = 0;
    logic underflow = 0;

generate if (TEST_ID == 1) begin : checker_1
A01_COUNT_RANGE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            count <= DEPTH
        )
        else $error("A01: FIFO count out of range");
end endgenerate

generate if (TEST_ID == 2) begin : checker_2
A02_FULL:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            full == (count == DEPTH)
        )
        else $error("A02: Incorrect full flag");
end endgenerate

generate if (TEST_ID == 3) begin : checker_3
A03_EMPTY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            empty == (count == 0)
        )
        else $error("A03: Incorrect empty flag");
end endgenerate

generate if (TEST_ID == 4) begin : checker_4
A04_VALID:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            rd_valid == !empty
        )
        else $error("A04: Incorrect read valid");
end endgenerate

generate if (TEST_ID == 5) begin : checker_5
A05_READY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            wr_ready ==
                (!full || (rd_en && rd_valid))
        )
        else $error("A05: Incorrect write ready");
end endgenerate

generate if (TEST_ID == 6) begin : checker_6
A06_OVERFLOW:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            (wr_en && !wr_ready) |=> overflow
        )
        else $error("A06: Missing overflow event");
end endgenerate

generate if (TEST_ID == 7) begin : checker_7
A07_UNDERFLOW:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            (rd_en && !rd_valid) |=> underflow
        )
        else $error("A07: Missing underflow event");
end endgenerate

generate if (TEST_ID == 8) begin : checker_8
A08_STABILITY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            rd_valid && !rd_en
                |=> $stable(rd_data)
        )
        else $error("A08: Unconsumed data changed");
end endgenerate

generate if (TEST_ID == 9) begin : checker_9
A09_RESET:
        assert property (
            @(posedge clk)
            !rst_n |=>
                (empty && !full &&
                 count == 0 &&
                 !overflow && !underflow)
        )
        else $error("A09: FIFO reset failure");
end endgenerate

generate if (TEST_ID == 10) begin : checker_10
A10_FLAGS:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            !(full && empty)
        )
        else $error("A10: Full and empty both asserted");
end endgenerate

generate if (TEST_ID == 11) begin : checker_11
A11_KNOWN:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            !$isunknown({
                count, full, empty,
                almost_full, almost_empty,
                wr_ready, rd_valid,
                rd_data, overflow, underflow
            })
        )
        else $error("A11: Unknown FIFO output");
end endgenerate

    task automatic safe_values;

        count = 0;
        rd_data = 0;

        full = 0;
        empty = 1;

        almost_full = 0;
        almost_empty = 1;

        wr_en = 0;
        rd_en = 0;

        wr_ready = 1;
        rd_valid = 0;

        overflow = 0;
        underflow = 0;

    endtask

    initial begin

        safe_values();

        repeat (3) @(negedge clk);

        rst_n = 1;

        repeat (2) @(negedge clk);

        case (TEST_ID)

            1: begin
                count = 17;
                @(negedge clk);
            end

            2: begin
                count = 16;
                full = 0;
                @(negedge clk);
            end

            3: begin
                count = 0;
                empty = 0;
                @(negedge clk);
            end

            4: begin
                empty = 1;
                rd_valid = 1;
                @(negedge clk);
            end

            5: begin
                full = 0;
                wr_ready = 0;
                @(negedge clk);
            end

            6: begin
                wr_en = 1;
                wr_ready = 0;

                @(negedge clk);

                wr_en = 0;
                wr_ready = 1;
                overflow = 0;

                @(negedge clk);
            end

            7: begin
                rd_en = 1;
                rd_valid = 0;

                @(negedge clk);

                rd_en = 0;
                underflow = 0;

                @(negedge clk);
            end

            8: begin
                count = 1;
                empty = 0;
                rd_valid = 1;
                rd_en = 0;
                rd_data = 8'hA5;

                @(negedge clk);

                rd_data = 8'h5A;

                @(negedge clk);

                rd_valid = 0;

                // Keep data stable for outstanding
                // assertion evaluation.
                @(negedge clk);
            end

            9: begin
                rst_n = 0;

                @(negedge clk);

                overflow = 1;

                @(negedge clk);

                overflow = 0;

                @(negedge clk);

                rst_n = 1;
            end

            10: begin
                full = 1;
                empty = 1;
                @(negedge clk);
            end

            11: begin
                rd_data = 8'hxx;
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


module uart_sync_fifo_negative_tb;

    wire [10:0] done;

    generate
        for (genvar i = 0; i < 11; i++) begin : g_test

            fifo_negative_case #(
                .TEST_ID(i+1)
            ) checker_inst (
                .done(done[i])
            );

        end
    endgenerate

    initial begin

        $display("FIFO NEGATIVE ASSERTION VERIFICATION");

        wait (&done);

        $display("NEGATIVE SCENARIOS EXECUTED: 11 / 11");

        $display("EXPECTED ASSERTION LOG AUDIT REQUIRED");

        $finish;

    end

    initial begin

        #10000;

        $fatal(1, "NEGATIVE TEST TIMEOUT");

    end

endmodule
