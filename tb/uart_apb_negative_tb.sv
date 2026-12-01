`timescale 1ns / 1ps

module apb_negative_case #(
    parameter int TEST_ID = 1
)(
    output logic done = 0
);

    localparam logic [11:0] TX_DATA = 12'h000;
    localparam logic [11:0] RX_DATA = 12'h004;
    localparam logic [11:0] CONTROL = 12'h008;

    logic PCLK = 0;
    logic PRESETn = 0;

    always #5 PCLK = ~PCLK;

    logic PSEL = 0;
    logic PENABLE = 0;
    logic PWRITE = 0;

    logic [11:0] PADDR = 0;

    logic [31:0] PWDATA = 0;
    logic [31:0] PRDATA = 0;

    logic PREADY = 1;
    logic PSLVERR = 0;

    // Synthetic checker interface.
    // No actual UART DUT is instantiated.

    logic tx_valid = 0;
    logic tx_ready = 1;

    logic rx_valid = 0;
    logic rx_ready = 0;

generate if (TEST_ID == 1) begin : checker_1
A01_ACCESS_SELECT: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PENABLE |-> PSEL
    ) else $error("A01: Access without select");
end endgenerate

generate if (TEST_ID == 2) begin : checker_2
A02_SETUP_ACCESS: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && !PENABLE
        |=> PSEL && PENABLE &&
        $stable({PADDR,PWRITE,PWDATA})
    ) else $error("A02: Invalid setup to access");
end endgenerate

generate if (TEST_ID == 3) begin : checker_3
A03_WAIT_STABILITY: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE && !PREADY
        |=> PSEL && PENABLE &&
        $stable({PADDR,PWRITE,PWDATA})
    ) else $error("A03: APB wait stability");
end endgenerate

generate if (TEST_ID == 4) begin : checker_4
A04_ACCESS_END: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE && PREADY
        |=> !PENABLE
    ) else $error("A04: Missing next setup or idle");
end endgenerate

generate if (TEST_ID == 5) begin : checker_5
A05_ERROR_RESPONSE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSLVERR |-> PSEL && PENABLE && PREADY
    ) else $error("A05: Invalid slave error");
end endgenerate

generate if (TEST_ID == 6) begin : checker_6
A06_TX_HANDSHAKE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        tx_valid && tx_ready
        |-> PSEL && PENABLE && PREADY &&
            PWRITE && !PSLVERR &&
            PADDR == TX_DATA
    ) else $error("A06: Illegal TX enqueue");
end endgenerate

generate if (TEST_ID == 7) begin : checker_7
A07_RX_HANDSHAKE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        rx_ready
        |-> PSEL && PENABLE && PREADY &&
            !PWRITE && !PSLVERR &&
            PADDR == RX_DATA && rx_valid
    ) else $error("A07: Illegal RX dequeue");
end endgenerate

generate if (TEST_ID == 8) begin : checker_8
A08_SETUP_NO_SIDE_EFFECT: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && !PENABLE
        |-> !tx_valid && !rx_ready
    ) else $error("A08: Setup phase side effect");
end endgenerate

generate if (TEST_ID == 9) begin : checker_9
A09_NO_UNKNOWN_RESPONSE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE
        |-> !$isunknown({PREADY,PSLVERR,PRDATA})
    ) else $error("A09: Unknown APB response");
end endgenerate

generate if (TEST_ID == 10) begin : checker_10
A10_WAIT_ADDRESS: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE && !PREADY
        |-> PWRITE && PADDR == TX_DATA
    ) else $error("A10: Unexpected APB wait");
end endgenerate

    task automatic safe_values;

        PSEL = 0;
        PENABLE = 0;
        PWRITE = 0;

        PADDR = 0;
        PWDATA = 0;
        PRDATA = 0;

        PREADY = 1;
        PSLVERR = 0;

        tx_valid = 0;
        tx_ready = 1;

        rx_valid = 0;
        rx_ready = 0;

    endtask

    initial begin

        safe_values();

        repeat (3) @(negedge PCLK);

        PRESETn = 1;

        repeat (2) @(negedge PCLK);

        case (TEST_ID)

            // A01: Access without select.

            1: begin

                PSEL = 0;
                PENABLE = 1;

                @(negedge PCLK);

            end

            // A02: Setup not followed by access.

            2: begin

                PSEL = 1;
                PENABLE = 0;

                PADDR = CONTROL;

                @(negedge PCLK);

                safe_values();

                @(negedge PCLK);

            end

            // A03: Address/data changes
            // during a stalled transfer.

            3: begin

                PSEL = 1;
                PENABLE = 1;
                PWRITE = 1;

                PADDR = TX_DATA;
                PWDATA = 32'hA5;

                PREADY = 0;

                @(negedge PCLK);

                PWDATA = 32'h5A;

                PREADY = 1;

                @(negedge PCLK);

            end

            // A04: Access remains asserted
            // after a completed transaction.

            4: begin

                PSEL = 1;
                PENABLE = 1;
                PREADY = 1;

                repeat (2) @(negedge PCLK);

            end

            // A05: Error outside valid access.

            5: begin

                PSEL = 0;
                PENABLE = 0;

                PSLVERR = 1;

                @(negedge PCLK);

            end

            // A06: TX enqueue without APB access.

            6: begin

                tx_valid = 1;
                tx_ready = 1;

                PSEL = 0;

                @(negedge PCLK);

            end

            // A07: RX dequeue without APB access.

            7: begin

                rx_valid = 1;
                rx_ready = 1;

                PSEL = 0;

                @(negedge PCLK);

            end

            // A08: Setup phase side effect.

            8: begin

                PSEL = 1;
                PENABLE = 0;

                PWRITE = 1;
                PADDR = TX_DATA;

                tx_valid = 1;

                @(negedge PCLK);

            end

            // A09: Unknown response data.

            9: begin

                PSEL = 1;
                PENABLE = 1;

                PREADY = 1;

                PRDATA = 32'hXXXXXXXX;

                @(negedge PCLK);

            end

            // A10: Unexpected read wait state.

            10: begin

                PSEL = 1;
                PENABLE = 1;

                PWRITE = 0;
                PADDR = CONTROL;

                PREADY = 0;

                @(negedge PCLK);

            end

            default:

                $fatal(1,"INVALID NEGATIVE TEST ID");

        endcase

        safe_values();

        repeat (4) @(negedge PCLK);

        $display(
            "NEGATIVE SCENARIO COMPLETED: A%02d",
            TEST_ID
        );

        done = 1;

    end

endmodule


module uart_apb_negative_tb;

    wire [9:0] done;

    generate

        for (genvar i = 0; i < 10; i++) begin : g_test

            apb_negative_case #(
                .TEST_ID(i+1)
            ) checker_inst (
                .done(done[i])
            );

        end

    endgenerate

    initial begin

        $display("APB NEGATIVE ASSERTION VERIFICATION");

        wait (&done);

        $display("====================================");

        $display("NEGATIVE SCENARIOS EXECUTED: 10 / 10");

        $display("EXPECTED ASSERTION LOG AUDIT REQUIRED");

        $display("====================================");

        $finish;

    end

    initial begin

        #10000;

        $fatal(1,"APB NEGATIVE TEST TIMEOUT");

    end

endmodule

