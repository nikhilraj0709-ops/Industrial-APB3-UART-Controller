module fifo_data_formal #(
    parameter W=8,
    parameter D=16
)(
    input wire clk
);

    (* anyseq *) reg rst_n;

    (* anyseq *) reg wr_en;
    (* anyseq *) reg rd_en;

    (* anyseq *) reg [W-1:0] wr_data;

    // Arbitrary selection of a successful write.
    (* anyseq *) reg select_write;

    localparam CW=$clog2(D+1);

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

    wire push=wr_en && wr_ready;

    wire pop=rd_en && rd_valid;

    reg past_valid=0;

    reg tracking=0;

    reg [W-1:0] tracked_data;

    reg [CW-1:0] ahead=0;

    reg observed=0;

    always @(posedge clk) begin

        past_valid<=1;

        if(!past_valid)
            assume(!rst_n);

        if(!rst_n) begin

            tracking<=0;
            ahead<=0;
            observed<=0;

        end else begin

            if(!tracking) begin

                if(push && select_write) begin

                    tracking<=1;

                    tracked_data<=wr_data;

                    // Account for simultaneous pop.

                    ahead<=count-(pop ? 1 : 0);

                end

            end else begin

                // Every tracked item must still
                // occupy a valid FIFO position.

                assert(ahead<count);

                assert(ahead<D);

                assert(count>0);

                // First-word fall-through:
                // selected data must be visible
                // when it reaches the FIFO head.

                if(ahead==0) begin

                    assert(rd_valid);

                    assert(rd_data==tracked_data);

                    if(pop) begin

                        tracking<=0;
                        observed<=1;

                    end

                end else if(pop) begin

                    ahead<=ahead-1'b1;

                end

            end

        end

        if(past_valid) begin

            cover(rst_n && tracking);

            cover(rst_n && tracking &&
                  ahead==0 && pop);

            cover(rst_n && observed);

            cover(rst_n && full &&
                  push && pop && select_write);

            cover(rst_n && tracking &&
                  ahead==D-1);

            cover(!rst_n && tracking);

        end

    end

endmodule
