`timescale 1ns/1ps

module uart_cov_targeted (
    input wire PCLK,
    input wire start,
    output logic done = 0,

    input wire [31:0] PRDATA,
    input wire PREADY,
    input wire PSLVERR,
    input wire tx_serial,
    input wire irq,

    output wire [48:0] request_bus
);


    logic PRESETn = 0;
    logic [11:0] PADDR = 0;
    logic PSEL = 0;
    logic PENABLE = 0;
    logic PWRITE = 0;
    logic [31:0] PWDATA = 0;



    logic rx_serial = 1;

    int checks = 0;

    localparam time BIT_TIME = 1000ns;

    
    assign request_bus = {
        PRESETn,
        PSEL,
        PENABLE,
        PWRITE,
        PADDR,
        PWDATA,
        rx_serial
    };


    task automatic verify(
        input bit condition,
        input string description
    );
        if (!condition)
            $fatal(1, "FAIL: %s", description);

        checks++;
        $display("PASS: %s", description);
    endtask

    task automatic apb_access(
        input bit wr,
        input logic [11:0] addr,
        input logic [31:0] data,
        output logic [31:0] result,
        input bit expected_error
    );

        int timeout;
        timeout = 0;

        @(negedge PCLK);

        PSEL = 1;
        PENABLE = 0;
        PWRITE = wr;
        PADDR = addr;
        PWDATA = data;

        @(negedge PCLK);
        PENABLE = 1;

        @(posedge PCLK);

        while (PREADY !== 1'b1) begin

            timeout++;

            if (timeout > 200000)
                if (!done) $fatal(1, "APB TIMEOUT");

            @(posedge PCLK);

        end

        result = PRDATA;

        if (PSLVERR !== expected_error)
            $fatal(1,
                "APB ERROR MISMATCH ADDR=%h",
                addr);

        @(negedge PCLK);

        PSEL = 0;
        PENABLE = 0;
        PWRITE = 0;

    endtask

    task automatic wr(
        input logic [11:0] addr,
        input logic [31:0] data
    );

        logic [31:0] unused;

        apb_access(1, addr, data, unused, 0);

    endtask

    task automatic rd(
        input logic [11:0] addr,
        output logic [31:0] data
    );

        apb_access(0, addr, 0, data, 0);

    endtask

    task automatic reset_dut;

        @(negedge PCLK);

        PRESETn = 0;
        rx_serial = 1;
        PSEL = 0;
        PENABLE = 0;

        repeat (10) @(negedge PCLK);

        PRESETn = 1;

        repeat (20) @(negedge PCLK);

        // 1 Mbps, 100 MHz clock.

        wr(12'h028, 32'd1000000);

        // RX even parity, two stop bits.
        // CONTROL[4:3] = 01, CONTROL[5] = 1.

        wr(12'h008, 32'h28);

    endtask

    task automatic send_frame(
        input logic [7:0] data,
        input bit bad_parity,
        input bit bad_second_stop
    );

        @(negedge PCLK);

        rx_serial = 0;
        #(BIT_TIME);

        for (int i = 0; i < 8; i++) begin

            rx_serial = data[i];
            #(BIT_TIME);

        end

        rx_serial = (^data) ^ bad_parity;
        #(BIT_TIME);

        // First stop bit is always valid.

        rx_serial = 1;
        #(BIT_TIME);

        // Independently corrupt second stop bit.

        rx_serial = !bad_second_stop;
        #(BIT_TIME);

        rx_serial = 1;

        #(2 * BIT_TIME);

    endtask

    task automatic check_error(
        input logic [4:0] expected
    );

        logic [31:0] value;

        rd(12'h014, value);

        verify(
            value === {27'b0, expected},
            $sformatf(
                "ERROR_STATUS expected=%h observed=%h",
                expected, value
            )
        );

    endtask

    task automatic check_recovery(
        input logic [7:0] payload
    );

        logic [31:0] value;

        wr(12'h014, 32'h1F);
        wr(12'h020, 32'h7FF);

        check_error(5'h00);

        send_frame(payload, 0, 0);

        rd(12'h004, value);

        verify(
            value[7:0] === payload,
            "Post-error serial recovery"
        );

        check_error(5'h00);

    endtask


    task automatic send_one_stop(
        input logic [7:0] payload,
        input bit bad_parity,
        input bit bad_stop
    );

        @(negedge PCLK);

        rx_serial = 0;
        #(BIT_TIME);

        for (int k = 0; k < 8; k++) begin
            rx_serial = payload[k];
            #(BIT_TIME);
        end

        rx_serial = (^payload) ^ bad_parity;
        #(BIT_TIME);

        rx_serial = !bad_stop;
        #(BIT_TIME);

        rx_serial = 1;
        #(3 * BIT_TIME);

    endtask

    logic [31:0] value;

    initial begin
        wait(start === 1'b1);

        // ------------------------------------
        // SCENARIO 1: STATUS register
        // ------------------------------------

        reset_dut();

        rd(12'h00C, value);

        verify(
            value === 32'h00001550,
            "Complete idle STATUS register"
        );

        // ------------------------------------
        // SCENARIO 2: Second stop-bit error
        // ------------------------------------

        send_frame(8'hA5, 0, 1);

        check_error(5'h02);

        rd(12'h00C, value);

        verify(
            value[14] === 1'b1,
            "STATUS sticky error indication"
        );

        rd(12'h010, value);

        verify(
            value[31:16] === 16'd0,
            "Corrupted stop-bit frame discarded"
        );

        check_recovery(8'h3C);

        // ------------------------------------
        // SCENARIO 3: Two-stop parity error
        // ------------------------------------

        send_frame(8'h96, 1, 0);

        check_error(5'h01);

        rd(12'h010, value);

        verify(
            value[31:16] === 16'd0,
            "Parity corrupted frame discarded"
        );

        check_recovery(8'h69);

        // ------------------------------------
        // SCENARIO 4: RX FIFO thresholds
        // ------------------------------------

        reset_dut();

        send_frame(8'h00, 0, 0);

        rd(12'h00C, value);

        verify(
            value[13] && !value[6] && value[10],
            "RX FIFO one-byte status"
        );

        for (int i = 1; i < 15; i++)
            send_frame(8'(i), 0, 0);

        rd(12'h00C, value);

        verify(
            value[9] && !value[5],
            "RX FIFO almost-full status"
        );

        send_frame(8'd15, 0, 0);

        rd(12'h00C, value);

        verify(
            value[5] && value[9],
            "RX FIFO full status"
        );

        // ------------------------------------
        // SCENARIO 5: Pending RX and overrun
        // ------------------------------------

        send_frame(8'd16, 0, 0);

        rd(12'h00C, value);

        verify(
            value[11] === 1'b1,
            "RX pending byte indication"
        );

        send_frame(8'hEE, 0, 0);

        check_error(5'h04);

        // FIFO contents plus pending byte
        // must be preserved in order.

        for (int i = 0; i < 17; i++) begin

            rd(12'h004, value);

            verify(
                value[7:0] === 8'(i),
                $sformatf(
                    "RX FIFO preserved byte %0d", i
                )
            );

        end

        rd(12'h010, value);

        verify(
            value[31:16] === 16'd0,
            "RX FIFO drained after overrun"
        );

        check_recovery(8'hC7);

        // ------------------------------------
        // SCENARIO 6: TX FIFO backpressure
        // ------------------------------------

        reset_dut();

        for (int i = 0; i < 17; i++)
            wr(12'h000, 32'(i));

        rd(12'h00C, value);

        verify(
            value[0] && value[2],
            "TX active and UART busy status"
        );

        verify(
            value[3] && value[7] && !value[12],
            "TX full, almost full, not ready"
        );

        #(250 * BIT_TIME);

        rd(12'h00C, value);

        verify(
            value === 32'h00001550,
            "Idle status after TX drain"
        );

        $display("==============================");
        
        // RX_DIRECTED_CLOSURE_BEGIN

        $display("RX GAP CLOSURE: START");

        // Test 1: False start.
        // 1 Mbps, a short pulse below half a bit.

        reset_dut();
        wr(12'h018, 32'h7FF);

        wr(12'h008, 32'h08);

        @(negedge PCLK);

        rx_serial = 0;
        #(BIT_TIME / 4);
        rx_serial = 1;

        #(5 * BIT_TIME);

        check_error(5'h08);

        rd(12'h010, value);

        verify(
            value[31:16] === 16'd0,
            "False start discarded"
        );

        wr(12'h014, 32'h1F);
        wr(12'h020, 32'h7FF);

        check_error(5'h00);

        send_one_stop(8'hA5, 0, 0);

        rd(12'h004, value);

        verify(
            value[7:0] === 8'hA5,
            "False-start recovery"
        );

        $display("RX_GAP_PASS: FALSE_START");

        // Test 2: First stop-bit framing error.

        reset_dut();
        wr(12'h018, 32'h7FF);

        wr(12'h008, 32'h08);

        send_one_stop(8'h69, 0, 1);

        check_error(5'h02);

        rd(12'h010, value);

        verify(
            value[31:16] === 16'd0,
            "First stop error discarded"
        );

        wr(12'h014, 32'h1F);
        wr(12'h020, 32'h7FF);

        send_one_stop(8'h96, 0, 0);

        rd(12'h004, value);

        verify(
            value[7:0] === 8'h96,
            "First stop error recovery"
        );

        check_error(5'h00);

        $display("RX_GAP_PASS: FIRST_STOP_FRAMING");

        // Test 3: Single-stop parity error.

        reset_dut();
        wr(12'h018, 32'h7FF);

        wr(12'h008, 32'h08);

        send_one_stop(8'h3C, 1, 0);

        check_error(5'h01);

        rd(12'h010, value);

        verify(
            value[31:16] === 16'd0,
            "Single-stop parity frame discarded"
        );

        wr(12'h014, 32'h1F);
        wr(12'h020, 32'h7FF);

        send_one_stop(8'hC3, 0, 0);

        rd(12'h004, value);

        verify(
            value[7:0] === 8'hC3,
            "Single-stop parity recovery"
        );

        check_error(5'h00);

        $display("RX_GAP_PASS: SINGLE_STOP_PARITY");

        // Test 4: Single-stop FIFO overrun.
        // Sixteen FIFO entries plus one pending byte.

        reset_dut();
        wr(12'h018, 32'h7FF);

        wr(12'h008, 32'h08);

        for (int k = 0; k < 17; k++)
            send_one_stop(8'(k), 0, 0);

        rd(12'h010, value);

        verify(
            value[31:16] === 16'd16,
            "Single-stop RX FIFO full"
        );

        send_one_stop(8'hEE, 0, 0);

        check_error(5'h04);

        for (int k = 0; k < 17; k++) begin

            rd(12'h004, value);

            verify(
                value[7:0] === 8'(k),
                $sformatf(
                    "Single-stop preserved byte %0d", k
                )
            );

        end

        rd(12'h010, value);

        verify(
            value[31:16] === 16'd0,
            "Single-stop FIFO drained"
        );

        wr(12'h014, 32'h1F);
        wr(12'h020, 32'h7FF);

        send_one_stop(8'hF0, 0, 0);

        rd(12'h004, value);

        verify(
            value[7:0] === 8'hF0,
            "Single-stop overrun recovery"
        );

        check_error(5'h00);

        $display("RX_GAP_PASS: SINGLE_STOP_OVERRUN");

        $display("RX DIRECTED GAP TESTS: 4/4 PASS");

        // RX_DIRECTED_CLOSURE_END


        // FINAL_TOGGLE_STIMULUS_BEGIN

        reset_dut();

        // Exercise every legal baud configuration bit.

        for (int b = 0; b < 22; b++) begin

            wr(12'h028, 32'd1 << b);

            rd(12'h02C, value);

            verify(
                value === (32'd1 << b),
                $sformatf(
                    "Walking baud bit %0d", b
                )
            );

        end

        wr(12'h028, 32'd6250000);

        rd(12'h02C, value);

        verify(
            value === 32'd6250000,
            "Maximum legal baud"
        );

        wr(12'h028, 32'd1000000);

        rd(12'h02C, value);

        verify(
            value === 32'd1000000,
            "Nominal baud restored"
        );

        // Exercise all writable interrupt enable bits.

        for (int b = 0; b < 11; b++) begin

            wr(12'h018, 32'd1 << b);

            rd(12'h018, value);

            verify(
                value === (32'd1 << b),
                $sformatf(
                    "IRQ walking enable bit %0d", b
                )
            );

        end

        wr(12'h018, 32'h7FF);

        rd(12'h018, value);

        verify(
            value === 32'h7FF,
            "All IRQ bits enabled"
        );

        wr(12'h018, 32'h0);

        rd(12'h018, value);

        verify(
            value === 32'h0,
            "All IRQ bits disabled"
        );

        // Exercise all legal CONTROL register bits.

        for (int b = 0; b < 6; b++) begin

            wr(12'h008, 32'd1 << b);

            rd(12'h008, value);

            verify(
                value === (32'd1 << b),
                $sformatf(
                    "CONTROL walking bit %0d", b
                )
            );

        end

        // Restore eight-bit even-parity RX,
        // single stop bit.

        wr(12'h008, 32'h08);

        // Exercise FIFO data, pointers and wraparound.

        for (int round = 0; round < 4; round++) begin

            for (int k = 0; k < 16; k++) begin

                if ((k & 1) == 0)
                    send_one_stop(8'hFF, 0, 0);
                else
                    send_one_stop(8'h00, 0, 0);

            end

            rd(12'h010, value);

            verify(
                value[31:16] === 16'd16,
                "Toggle audit RX FIFO full"
            );

            for (int k = 0; k < 16; k++) begin

                rd(12'h004, value);

                verify(
                    value[7:0] ===
                    (((k & 1) == 0) ? 8'hFF : 8'h00),
                    "Toggle audit RX data integrity"
                );

            end

            rd(12'h010, value);

            verify(
                value[31:16] === 16'd0,
                "Toggle audit RX FIFO empty"
            );

            for (int k = 0; k < 16; k++) begin

                if ((k & 1) == 0)
                    wr(12'h000, 32'hFF);
                else
                    wr(12'h000, 32'h00);

            end

            #(250 * BIT_TIME);

            rd(12'h00C, value);

            verify(
                !value[0] && !value[2],
                "Toggle audit TX drained"
            );

        end

        check_error(5'h00);

        wr(12'h014, 32'h1F);
        wr(12'h020, 32'h7FF);

        
        // Close the remaining reachable arithmetic bit.

        reset_dut();

        wr(12'h028, 32'd5000000);

        rd(12'h02C, value);

        verify(
            value === 32'd5000000,
            "High baud configuration accepted"
        );

        repeat (256) @(negedge PCLK);

        wr(12'h028, 32'd1000000);

        rd(12'h02C, value);

        verify(
            value === 32'd1000000,
            "Nominal baud restored"
        );

        $display("UPPER ARITHMETIC STIMULUS: PASS");

$display("FINAL_TOGGLE_STIMULUS: PASS");

        // FINAL_TOGGLE_STIMULUS_END

$display("TARGETED CHECKS: %0d", checks);
        $display("TARGETED COVERAGE REGRESSION: PASS");
        $display("==============================");

        
        @(negedge PCLK);

        PRESETn = 0;
        PSEL = 0;
        PENABLE = 0;
        done = 1;


    end

    initial begin
        wait(start === 1'b1);

        #10ms;

        if (!done) $fatal(1, "GLOBAL WATCHDOG TIMEOUT");

    end

endmodule





