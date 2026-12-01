`timescale 1ns / 1ps

module apb_irq_negative_case #(
    parameter int TEST_ID = 1
)(
    output logic done = 0
);

    localparam logic [11:0]
        IRQ_ENABLE = 12'h018,
        IRQ_CLEAR  = 12'h020;

    logic PCLK = 0;
    logic PRESETn = 0;

    always #5 PCLK = ~PCLK;

    logic PSEL = 0;
    logic PENABLE = 0;
    logic PWRITE = 0;
    logic PREADY = 1;
    logic PSLVERR = 0;

    logic [11:0] PADDR = 0;

    logic [31:0] PWDATA = 0;
    logic [31:0] PRDATA = 0;

    logic [10:0] irq_enable = 0;
    logic [10:0] irq_status = 0;
    logic [10:0] irq_pending = 0;

    logic irq_enable_wr = 0;
    logic irq_clear_wr = 0;

    logic irq = 0;

generate if (TEST_ID == 1) begin : checker_1
A01_IRQ:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        irq == (|(irq_status & irq_enable))
    )
    else $error("A01: IRQ aggregation failure");
end endgenerate

generate if (TEST_ID == 2) begin : checker_2
A02_PENDING:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        irq_pending ==
        (irq_status & irq_enable)
    )
    else $error("A02: Pending mask failure");
end endgenerate

generate if (TEST_ID == 3) begin : checker_3
A03_ENABLE_STROBE:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        irq_enable_wr |->
        (PSEL && PENABLE && PWRITE &&
         PREADY && !PSLVERR &&
         PADDR == IRQ_ENABLE)
    )
    else $error("A03: Illegal IRQ enable write");
end endgenerate

generate if (TEST_ID == 4) begin : checker_4
A04_CLEAR_STROBE:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        irq_clear_wr |->
        (PSEL && PENABLE && PWRITE &&
         PREADY && !PSLVERR &&
         PADDR == IRQ_CLEAR)
    )
    else $error("A04: Illegal IRQ clear write");
end endgenerate

generate if (TEST_ID == 5) begin : checker_5
A05_ENABLE_WRITE:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        irq_enable_wr |=>
        irq_enable == $past(PWDATA[10:0])
    )
    else $error("A05: IRQ enable update failure");
end endgenerate

generate if (TEST_ID == 6) begin : checker_6
A06_ENABLE_HOLD:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        !irq_enable_wr |=>
        $stable(irq_enable)
    )
    else $error("A06: Unauthorized enable update");
end endgenerate

generate if (TEST_ID == 7) begin : checker_7
A07_RESET:
    assert property (
        @(posedge PCLK)
        !PRESETn |=>
        (irq_enable == 0 &&
         (irq_status & 11'h7C4) == 0)
    )
    else $error("A07: IRQ reset failure");
end endgenerate

generate if (TEST_ID == 8) begin : checker_8
A08_KNOWN:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        !$isunknown({
            irq,irq_enable,
            irq_status,irq_pending,
            PREADY,PSLVERR,PRDATA
        })
    )
    else $error("A08: Unknown APB IRQ output");
end endgenerate

generate if (TEST_ID == 9) begin : checker_9
A09_WAIT_STABILITY:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE && !PREADY
        |=>
        PSEL && PENABLE &&
        ($stable(PADDR) && $stable(PWRITE) && $stable(PWDATA))
    )
    else $error("A09: APB controls changed during wait");
end endgenerate

    task automatic safe_values;

        PSEL = 0;
        PENABLE = 0;
        PWRITE = 0;
        PREADY = 1;
        PSLVERR = 0;

        PADDR = 0;
        PWDATA = 0;
        PRDATA = 0;

        irq_enable = 0;
        irq_status = 0;
        irq_pending = 0;

        irq_enable_wr = 0;
        irq_clear_wr = 0;

        irq = 0;

    endtask

    initial begin

        safe_values();

        repeat (3) @(negedge PCLK);

        PRESETn = 1;

        repeat (2) @(negedge PCLK);

        case (TEST_ID)

            // A01: Incorrect IRQ aggregation.

            1: begin

                irq_enable = 11'h001;
                irq_status = 11'h001;
                irq = 0;

                @(negedge PCLK);

                safe_values();

            end

            // A02: Incorrect pending mask.

            2: begin

                irq_enable = 11'h001;
                irq_status = 11'h001;
                irq_pending = 0;

                @(negedge PCLK);

                safe_values();

            end

            // A03: Illegal IRQ enable write.

            3: begin

                PSEL = 0;
                PENABLE = 0;

                irq_enable_wr = 1;

                @(negedge PCLK);

                safe_values();

            end

            // A04: Illegal IRQ clear write.

            4: begin

                PSEL = 0;
                PENABLE = 0;

                irq_clear_wr = 1;

                @(negedge PCLK);

                safe_values();

            end

            // A05: Enable write fails to update.

            5: begin

                irq_enable_wr = 1;
                PWDATA = 32'h000007FF;

                @(negedge PCLK);

                irq_enable_wr = 0;
                irq_enable = 0;

                @(negedge PCLK);

                safe_values();

            end

            // A06: Enable changes without write.

            6: begin

                irq_enable_wr = 0;
                irq_enable = 11'h001;

                // Hold the changed value to avoid
                // a second unauthorized transition.

                repeat (3) @(negedge PCLK);

            end

            // A07: Incorrect reset behavior.

            7: begin

                PRESETn = 0;

                @(negedge PCLK);

                PRESETn = 1;

                irq_enable = 11'h001;
                irq_status = 11'h004;

                @(negedge PCLK);

                safe_values();

            end

            // A08: Unknown APB IRQ output.

            8: begin

                PRDATA = 32'hxxxxxxxx;

                @(negedge PCLK);

                safe_values();

            end

            // A09: APB controls change while stalled.

            9: begin

                PSEL = 1;
                PENABLE = 1;
                PWRITE = 1;
                PREADY = 0;

                PADDR = 12'h000;
                PWDATA = 32'h000000A5;

                @(negedge PCLK);

                // Illegal address change on the
                // next access cycle.

                PADDR = 12'h008;

                // Complete the transfer to prevent
                // another wait-state obligation.

                PREADY = 1;

                @(negedge PCLK);

                safe_values();

            end

            default:

                $fatal(1,"INVALID NEGATIVE TEST ID");

        endcase

        repeat (4) @(negedge PCLK);

        $display(
            "NEGATIVE SCENARIO COMPLETED: A%02d",
            TEST_ID
        );

        done = 1;

    end

endmodule


module uart_apb_irq_negative_tb;

    wire [8:0] done;

    generate

        for (genvar i=0; i<9; i++) begin : g_test

            apb_irq_negative_case #(
                .TEST_ID(i+1)
            ) checker_inst (
                .done(done[i])
            );

        end

    endgenerate

    initial begin

        $display("APB IRQ NEGATIVE ASSERTION VERIFICATION");

        wait (&done);

        $display("====================================");

        $display("NEGATIVE SCENARIOS EXECUTED: 9 / 9");

        $display("EXPECTED ASSERTION LOG AUDIT REQUIRED");

        $display("====================================");

        $finish;

    end

    initial begin

        #10000;

        $fatal(1,"APB IRQ NEGATIVE TEST TIMEOUT");

    end

endmodule


