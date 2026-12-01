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

