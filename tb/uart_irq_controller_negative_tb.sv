`timescale 1ns / 1ps

module irq_negative_case #(
    parameter int TEST_ID = 1
)(
    output logic done = 0
);

    logic clk = 0;
    logic rst_n = 0;

    always #5 clk = ~clk;

    logic [10:0] sources = 0;

    logic irq_enable_wr = 0;
    logic [10:0] irq_enable_wdata = 0;

    logic irq_clear_wr = 0;
    logic [10:0] irq_clear_wdata = 0;

    logic [10:0] irq_enable = 0;
    logic [10:0] irq_status = 0;
    logic [10:0] irq_pending = 0;

    logic irq = 0;

generate if (TEST_ID == 1) begin : checker_1
A01_PENDING:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        irq_pending == (irq_status & irq_enable)
    )
    else $error("A01: Incorrect pending mask");
end endgenerate

generate if (TEST_ID == 2) begin : checker_2
A02_IRQ:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        irq == (|irq_pending)
    )
    else $error("A02: Incorrect IRQ output");
end endgenerate

generate if (TEST_ID == 3) begin : checker_3
A03_DISABLED:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        irq_enable == 0 |-> !irq
    )
    else $error("A03: Disabled interrupt asserted");
end endgenerate

generate if (TEST_ID == 4) begin : checker_4
A04_ENABLE_WRITE:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        irq_enable_wr
        |=> irq_enable == $past(irq_enable_wdata)
    )
    else $error("A04: Enable write failed");
end endgenerate

generate if (TEST_ID == 5) begin : checker_5
A05_ENABLE_HOLD:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        !irq_enable_wr |=> $stable(irq_enable)
    )
    else $error("A05: Enable changed without write");
end endgenerate

generate if (TEST_ID == 6) begin : checker_6
A06_LEVEL_STATUS:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        (irq_status & 11'h03B) ==
        (sources & 11'h03B)
    )
    else $error("A06: Incorrect level status");
end endgenerate

generate if (TEST_ID == 7) begin : checker_7
A07_RESET:
    assert property (
        @(posedge clk)
        !rst_n |=>
        (irq_enable == 0 &&
         (irq_status & 11'h7C4) == 0)
    )
    else $error("A07: Reset failed");
end endgenerate

generate if (TEST_ID == 8) begin : checker_8
A08_KNOWN:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        !$isunknown({
            irq_enable,
            irq_status,
            irq_pending,
            irq
        })
    )
    else $error("A08: Unknown interrupt output");
end endgenerate

    task automatic safe_values;

        sources = 0;

        irq_enable_wr = 0;
        irq_enable_wdata = 0;

        irq_clear_wr = 0;
        irq_clear_wdata = 0;

        irq_enable = 0;
        irq_status = 0;
        irq_pending = 0;

        irq = 0;

    endtask

    initial begin

        safe_values();

        repeat (3) @(negedge clk);

        rst_n = 1;

        repeat (2) @(negedge clk);

        case (TEST_ID)

            // A01: Incorrect pending mask.

            1: begin

                irq_enable = 11'h001;
                irq_status = 11'h001;

                irq_pending = 0;

                @(negedge clk);

                safe_values();

            end

            // A02: Incorrect IRQ output.

            2: begin

                irq_pending = 11'h001;

                irq = 0;

                @(negedge clk);

                safe_values();

            end

            // A03: IRQ asserted while disabled.

            3: begin

                irq_enable = 0;

                irq = 1;

                @(negedge clk);

                safe_values();

            end

            // A04: Enable write not reflected
            // in the register.

            4: begin

                irq_enable_wr = 1;

                irq_enable_wdata = 11'h7FF;

                @(negedge clk);

                irq_enable_wr = 0;

                irq_enable = 0;

                @(negedge clk);

                safe_values();

            end

            // A05: Unauthorized enable change.

            5: begin

                irq_enable_wr = 0;

                irq_enable = 11'h001;

                @(negedge clk);

                // Hold the changed value to avoid
                // generating a second violation.

                repeat (2) @(negedge clk);

            end

            // A06: Incorrect level status.

            6: begin

                sources = 11'h001;

                irq_status = 0;

                @(negedge clk);

                safe_values();

            end

            // A07: Failed synchronous reset.

            7: begin

                rst_n = 0;

                @(negedge clk);

                rst_n = 1;

                irq_enable = 11'h001;

                irq_status = 11'h004;

                @(negedge clk);

                safe_values();

            end

            // A08: Unknown output.

            8: begin

                irq_status = 11'bxxxxxxxxxxx;

                @(negedge clk);

                safe_values();

            end

            default:

                $fatal(1,"INVALID IRQ NEGATIVE TEST ID");

        endcase

        repeat (4) @(negedge clk);

        $display(
            "NEGATIVE SCENARIO COMPLETED: A%02d",
            TEST_ID
        );

        done = 1;

    end

endmodule


module uart_irq_controller_negative_tb;

    wire [7:0] done;

    generate

        for (genvar i = 0; i < 8; i++) begin : g_test

            irq_negative_case #(
                .TEST_ID(i+1)
            ) checker_inst (
                .done(done[i])
            );

        end

    endgenerate

    initial begin

        $display("IRQ NEGATIVE ASSERTION VERIFICATION");

        wait (&done);

        $display("====================================");

        $display("NEGATIVE SCENARIOS EXECUTED: 8 / 8");

        $display("EXPECTED ASSERTION LOG AUDIT REQUIRED");

        $display("====================================");

        $finish;

    end

    initial begin

        #10000;

        $fatal(1,"IRQ NEGATIVE TEST TIMEOUT");

    end

endmodule

