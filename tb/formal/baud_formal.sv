module baud_formal(input wire clk);

    (* anyseq *) reg rst_n;
    (* anyseq *) reg cfg_valid;
    (* anyseq *) reg cfg_idle;
    (* anyseq *) reg [31:0] cfg_baud;

    wire cfg_allowed;
    wire cfg_applied;
    wire cfg_rejected;

    wire [31:0] active_baud;

    wire baud_tick,os_tick;

    uart_baud_programmable #(
        .CLK_FREQ_HZ(100000000),
        .RESET_BAUD(115200)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),

        .cfg_valid(cfg_valid),
        .cfg_idle(cfg_idle),
        .cfg_baud(cfg_baud),

        .cfg_allowed(cfg_allowed),
        .cfg_applied(cfg_applied),
        .cfg_rejected(cfg_rejected),

        .active_baud(active_baud),

        .baud_tick(baud_tick),
        .os_tick(os_tick)
    );

    reg past_valid=0;

    always @(posedge clk) begin

        past_valid <= 1;

        if(!past_valid)
            assume(!rst_n);

        if(past_valid) begin

            assert(active_baud > 0);

            assert(active_baud <= 6250000);

            assert(
                cfg_allowed ==
                (
                    rst_n &&
                    cfg_idle &&
                    cfg_baud != 0 &&
                    cfg_baud <= 6250000
                )
            );

            assert(
                !(cfg_applied && cfg_rejected)
            );

            if(baud_tick)
                assert(os_tick);

            if(!$past(rst_n)) begin

                assert(active_baud == 115200);
                assert(!cfg_applied);
                assert(!cfg_rejected);
                assert(!baud_tick);
                assert(!os_tick);

            end else begin

                assert(
                    cfg_applied ==
                    $past(cfg_valid && cfg_allowed)
                );

                assert(
                    cfg_rejected ==
                    $past(cfg_valid && !cfg_allowed)
                );

                if($past(cfg_valid && cfg_allowed))
                begin

                    assert(
                        active_baud ==
                        $past(cfg_baud)
                    );

                    assert(!baud_tick);
                    assert(!os_tick);

                end else begin

                    assert(
                        active_baud ==
                        $past(active_baud)
                    );

                end

            end

            cover(cfg_applied);

            cover(cfg_rejected);

            cover(
                rst_n &&
                cfg_valid &&
                !cfg_idle
            );

            cover(
                rst_n &&
                cfg_valid &&
                cfg_idle &&
                cfg_baud==0
            );

            cover(
                rst_n &&
                cfg_valid &&
                cfg_idle &&
                cfg_baud>6250000
            );

            cover(active_baud==6250000);

            cover(os_tick);

            cover(baud_tick);

            cover(
                !rst_n &&
                active_baud != 115200
            );

        end

    end

endmodule
