module irq_formal(input wire clk);

    (* anyseq *) reg rst_n;

    (* anyseq *) reg [10:0] sources;

    (* anyseq *) reg irq_enable_wr;
    (* anyseq *) reg irq_clear_wr;

    (* anyseq *) reg [10:0] irq_enable_wdata;
    (* anyseq *) reg [10:0] irq_clear_wdata;

    wire [10:0] irq_enable;
    wire [10:0] irq_status;
    wire [10:0] irq_pending;

    wire irq;

    localparam EVENT_MASK = 11'h7C4;
    localparam LEVEL_MASK = 11'h03B;

    uart_irq_controller dut (
        .clk(clk),
        .rst_n(rst_n),

        .tx_fifo_empty(sources[0]),
        .tx_fifo_almost_empty(sources[1]),
        .tx_done(sources[2]),

        .rx_data_available(sources[3]),
        .rx_fifo_almost_full(sources[4]),
        .rx_fifo_full(sources[5]),

        .parity_error(sources[6]),
        .framing_error(sources[7]),
        .overrun_error(sources[8]),
        .false_start(sources[9]),
        .fifo_internal_error(sources[10]),

        .irq_enable_wr(irq_enable_wr),
        .irq_enable_wdata(irq_enable_wdata),

        .irq_clear_wr(irq_clear_wr),
        .irq_clear_wdata(irq_clear_wdata),

        .irq_enable(irq_enable),
        .irq_status(irq_status),
        .irq_pending(irq_pending),
        .irq(irq)
    );

    reg past_valid=0;

    wire [10:0] events =
        sources & EVENT_MASK;

    wire [10:0] clear =
        irq_clear_wr ?
        (irq_clear_wdata & EVENT_MASK) : 0;

    always @(posedge clk) begin

        past_valid <= 1;

        if(!past_valid)
            assume(!rst_n);

        if(past_valid) begin

            // Level status cannot be cleared by W1C.

            assert(
                (irq_status & LEVEL_MASK) ==
                (sources & LEVEL_MASK)
            );

            // Masking and IRQ output.

            assert(
                irq_pending ==
                (irq_enable & irq_status)
            );

            assert(
                irq ==
                (rst_n && (|irq_pending))
            );

            if(!$past(rst_n)) begin

                assert(irq_enable == 0);

                assert(
                    (irq_status & EVENT_MASK)==0
                );

            end else begin

                // Independent enable register model.

                if($past(irq_enable_wr))
                    assert(
                        irq_enable ==
                        $past(irq_enable_wdata)
                    );
                else
                    assert(
                        irq_enable ==
                        $past(irq_enable)
                    );

                // Sticky events and W1C semantics.
                // Hardware set dominates software clear.

                assert(
                    (irq_status & EVENT_MASK) ==
                    (
                        (
                            $past(irq_status & EVENT_MASK)
                            & ~$past(clear)
                        )
                        | $past(events)
                    )
                );

            end

            cover(rst_n && irq);

            cover(
                rst_n &&
                (|irq_status) &&
                !irq
            );

            cover(
                rst_n &&
                irq_clear_wr &&
                (|(events & clear))
            );

            cover(
                rst_n &&
                irq_clear_wr &&
                (|(irq_status & clear & ~events))
            );

            cover(
                rst_n &&
                irq_clear_wr &&
                (|(sources & LEVEL_MASK &
                   irq_clear_wdata))
            );

            cover(
                !rst_n &&
                irq_enable != 0
            );

        end

    end

endmodule
