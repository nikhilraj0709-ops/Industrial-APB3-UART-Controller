module fifo_formal #(
    parameter W = 8,
    parameter D = 16
)(
    input wire clk
);

    (* anyseq *) reg rst_n;
    (* anyseq *) reg wr_en;
    (* anyseq *) reg rd_en;
    (* anyseq *) reg [W-1:0] wr_data;

    localparam CW = $clog2(D+1);

    wire [CW-1:0] count;
    wire [W-1:0] rd_data;

    wire wr_ready,rd_valid;
    wire full,empty;
    wire almost_full,almost_empty;
    wire overflow,underflow;

    uart_sync_fifo #(
        .DATA_WIDTH(W),
        .DEPTH(D),
        .ALMOST_FULL_LEVEL(D-1),
        .ALMOST_EMPTY_LEVEL(1)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .wr_data(wr_data),
        .wr_en(wr_en),
        .wr_ready(wr_ready),
        .rd_data(rd_data),
        .rd_en(rd_en),
        .rd_valid(rd_valid),
        .full(full),
        .empty(empty),
        .almost_full(almost_full),
        .almost_empty(almost_empty),
        .count(count),
        .overflow(overflow),
        .underflow(underflow)
    );

    reg past_valid = 0;

    wire push = wr_en && wr_ready;
    wire pop  = rd_en && rd_valid;

    always @(posedge clk) begin

        past_valid <= 1;

        if (!past_valid)
            assume(!rst_n);

        if (past_valid) begin

            // FIFO occupancy invariant.

            assert(count <= D);

            // Status relationships.

            assert(full == (count == D));
            assert(empty == (count == 0));

            assert(almost_full == (count >= D-1));
            assert(almost_empty == (count <= 1));

            assert(rd_valid == !empty);

            assert(
                wr_ready ==
                (!full || (rd_en && rd_valid))
            );

            // Empty FIFO has no readable item.

            if(empty)
                assert(rd_data == 0);

            // Protection against invalid operations.

            if(pop)
                assert(count > 0);

            if(push && !pop)
                assert(count < D);

            // Synchronous reset and transition model.

            if(!$past(rst_n)) begin

                assert(count == 0);
                assert(!overflow);
                assert(!underflow);

            end else begin

                assert(
                    overflow ==
                    $past(wr_en && !wr_ready)
                );

                assert(
                    underflow ==
                    $past(rd_en && !rd_valid)
                );

                case($past({push,pop}))

                    2'b10:
                        assert(count == $past(count)+1);

                    2'b01:
                        assert(count == $past(count)-1);

                    default:
                        assert(count == $past(count));

                endcase

            end

            // Formal reachability checks.

            cover(rst_n && full);

            cover(rst_n && empty);

            cover(rst_n && full && push && pop);

            cover(rst_n && empty && wr_en && rd_en);

            cover(overflow);

            cover(underflow);

            cover(rst_n && push && !pop);

            cover(rst_n && pop && !push);

            cover(!rst_n && count > 0);

        end

    end

endmodule
