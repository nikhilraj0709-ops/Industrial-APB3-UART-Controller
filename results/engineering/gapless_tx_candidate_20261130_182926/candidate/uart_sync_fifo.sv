`timescale 1ns / 1ps

module uart_sync_fifo #(

    parameter int DATA_WIDTH = 8,
    parameter int DEPTH = 16,

    parameter int ALMOST_FULL_LEVEL = DEPTH - 1,
    parameter int ALMOST_EMPTY_LEVEL = 1,

    localparam int PTR_WIDTH =
        (DEPTH <= 1) ? 1 : $clog2(DEPTH),

    localparam int COUNT_WIDTH =
        $clog2(DEPTH + 1)

)(

    input  logic clk,
    input  logic rst_n,

    // Write interface

    input  logic [DATA_WIDTH-1:0] wr_data,
    input  logic                  wr_en,
    output logic                  wr_ready,

    // Read interface

    output logic [DATA_WIDTH-1:0] rd_data,
    input  logic                  rd_en,
    output logic                  rd_valid,

    // FIFO status

    output logic full,
    output logic empty,

    output logic almost_full,
    output logic almost_empty,

    output logic [COUNT_WIDTH-1:0] count,

    // Rejected transaction events

    output logic overflow,
    output logic underflow

);

    localparam logic [PTR_WIDTH-1:0] LAST_ADDR =
        PTR_WIDTH'(DEPTH - 1);

    localparam logic [COUNT_WIDTH-1:0] DEPTH_COUNT =
        COUNT_WIDTH'(DEPTH);

    localparam logic [COUNT_WIDTH-1:0] AF_LEVEL =
        COUNT_WIDTH'(ALMOST_FULL_LEVEL);

    localparam logic [COUNT_WIDTH-1:0] AE_LEVEL =
        COUNT_WIDTH'(ALMOST_EMPTY_LEVEL);

    logic [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    logic [PTR_WIDTH-1:0] wr_ptr;
    logic [PTR_WIDTH-1:0] rd_ptr;

    logic wr_fire;
    logic rd_fire;

    // Parameter validation

    initial begin

        if (DATA_WIDTH < 1)
            $fatal(1, "Invalid FIFO DATA_WIDTH");

        if (DEPTH < 2)
            $fatal(1, "FIFO DEPTH must be >= 2");

        if (ALMOST_FULL_LEVEL < 1 ||
            ALMOST_FULL_LEVEL > DEPTH)
            $fatal(1, "Invalid almost-full level");

        if (ALMOST_EMPTY_LEVEL < 0 ||
            ALMOST_EMPTY_LEVEL >= DEPTH)
            $fatal(1, "Invalid almost-empty level");

    end

    // Occupancy-based status

    assign full  = (count == DEPTH_COUNT);
    assign empty = (count == 0);

    assign almost_full  = (count >= AF_LEVEL);
    assign almost_empty = (count <= AE_LEVEL);

    // Read availability

    assign rd_valid = !empty;

    assign rd_fire = rd_en && rd_valid;

    // A full FIFO can accept a write if a
    // valid read occurs during the same cycle.

    assign wr_ready = !full || rd_fire;

    assign wr_fire = wr_en && wr_ready;

    // First-word fall-through read interface.
    // Output is defined as zero when empty.

    assign rd_data =
        rd_valid ? mem[rd_ptr] : '0;

    // Memory write
    // Memory array intentionally not reset.

    always_ff @(posedge clk) begin

        if (rst_n && wr_fire)
            mem[wr_ptr] <= wr_data;

    end

    // Pointer, occupancy and error control

    always_ff @(posedge clk) begin

        if (!rst_n) begin

            wr_ptr    <= '0;
            rd_ptr    <= '0;
            count     <= '0;

            overflow  <= 1'b0;
            underflow <= 1'b0;

        end
        else begin

            // Rejected requests generate events.

            overflow  <= wr_en && !wr_ready;
            underflow <= rd_en && !rd_valid;

            // Explicit pointer wraparound supports
            // non-power-of-two FIFO depths.

            if (wr_fire) begin

                if (wr_ptr == LAST_ADDR)
                    wr_ptr <= '0;
                else
                    wr_ptr <= wr_ptr + 1'b1;

            end

            if (rd_fire) begin

                if (rd_ptr == LAST_ADDR)
                    rd_ptr <= '0;
                else
                    rd_ptr <= rd_ptr + 1'b1;

            end

            // Occupancy update

            case ({wr_fire, rd_fire})

                2'b10:
                    count <= count + 1'b1;

                2'b01:
                    count <= count - 1'b1;

                2'b11:
                    count <= count;

                2'b00:
                    count <= count;

                default:
                    count <= count;

            endcase

        end

    end

endmodule
