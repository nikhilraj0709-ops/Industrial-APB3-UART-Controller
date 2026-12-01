`timescale 1ns / 1ps

module uart_cov_functional (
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

    localparam logic [11:0]
        TX_DATA      = 12'h000,
        RX_DATA      = 12'h004,
        CONTROL      = 12'h008,
        ERROR_STATUS = 12'h014,
        IRQ_ENABLE   = 12'h018,
        IRQ_STATUS   = 12'h01C,
        IRQ_CLEAR    = 12'h020,
        VERSION      = 12'h024,
        BAUD_CONFIG  = 12'h028,
        BAUD_ACTIVE  = 12'h02C,
        BAUD_STATUS  = 12'h030;

    logic PRESETn = 0;


    logic PSEL = 0;
    logic PENABLE = 0;
    logic PWRITE = 0;

    logic [11:0] PADDR = 0;
    logic [31:0] PWDATA = 0;



    logic rx_serial = 1;


    int transactions = 0;
    int expected_errors = 0;
    int rate_checks = 0;
    int tx_frames = 0;
    int rx_frames = 0;
    int busy_rejections = 0;
    int invalid_rejections = 0;

    
    assign request_bus = {
        PRESETn,
        PSEL,
        PENABLE,
        PWRITE,
        PADDR,
        PWDATA,
        rx_serial
    };


    // Independent APB master.

    task automatic transfer(
        input bit wr,
        input logic [11:0] addr,
        input logic [31:0] data,
        input bit exp_error,
        output logic [31:0] result
    );

        int timeout_count;

        timeout_count = 0;

        @(negedge PCLK);

        PSEL = 1;
        PENABLE = 0;
        PWRITE = wr;
        PADDR = addr;
        PWDATA = data;

        @(negedge PCLK);

        PENABLE = 1;

        do begin

            @(posedge PCLK);

            timeout_count++;

            if (timeout_count > 2000000)
                if (!done) $fatal(1,"APB TIMEOUT");

        end while (PREADY !== 1'b1);

        result = PRDATA;

        if (PSLVERR !== exp_error)
            $fatal(1,
                "APB RESPONSE addr=%h expected=%b actual=%b",
                addr,exp_error,PSLVERR
            );

        transactions++;

        if (exp_error)
            expected_errors++;

        @(negedge PCLK);

        PSEL = 0;
        PENABLE = 0;

    endtask

    task automatic wr_reg(
        input logic [11:0] addr,
        input logic [31:0] data,
        input bit exp_error = 0
    );

        logic [31:0] unused;

        transfer(1,addr,data,exp_error,unused);

    endtask

    task automatic rd_check(
        input logic [11:0] addr,
        input logic [31:0] expected,
        input logic [31:0] mask = 32'hFFFFFFFF
    );

        logic [31:0] actual;

        transfer(0,addr,0,0,actual);

        if ((actual & mask) !== (expected & mask))
            $fatal(1,
                "READ FAILURE addr=%h expected=%h actual=%h",
                addr,expected,actual
            );

    endtask

    task automatic wait_idle;

        logic [31:0] status;
        int retries;

        retries = 0;

        do begin

            transfer(0,BAUD_STATUS,0,0,status);

            retries++;

            if (retries > 100000)
                if (!done) $fatal(1,"UART IDLE TIMEOUT");

        end while (status[0] !== 1'b1);

    endtask

    // Serial receiver stimulus uses independent timing.

    task automatic send_rx(
        input logic [7:0] value,
        input int unsigned rate
    );

        real bit_period;

        bit_period = 1.0e9 / rate;

        @(negedge PCLK);

        rx_serial = 0;

        #(bit_period);

        for (int i=0; i<8; i++) begin

            rx_serial = value[i];

            #(bit_period);

        end

        rx_serial = 1;

        #(bit_period);

        repeat (30) @(negedge PCLK);

    endtask

    // Independent TX decoder.

    task automatic expect_tx(
        input logic [7:0] expected,
        input int unsigned rate
    );

        real bit_period;

        logic [7:0] actual;

        bit_period = 1.0e9 / rate;

        @(negedge tx_serial);

        #(bit_period/2.0);

        if (tx_serial !== 0)
            $fatal(1,"TX START BIT FAILURE");

        for (int i=0; i<8; i++) begin

            #(bit_period);

            actual[i] = tx_serial;

        end

        #(bit_period);

        if (tx_serial !== 1)
            $fatal(1,"TX STOP BIT FAILURE");

        if (actual !== expected)
            $fatal(1,
                "TX DATA FAILURE rate=%0d expected=%h actual=%h",
                rate,expected,actual
            );

        tx_frames++;

    endtask

    // Complete bidirectional test at a selected rate.

    task automatic verify_rate(
        input int unsigned rate
    );

        wait_idle();

        wr_reg(BAUD_CONFIG,rate);

        rd_check(BAUD_CONFIG,rate);
        rd_check(BAUD_ACTIVE,rate);

        // Clear previous TX completion event.

        wr_reg(IRQ_CLEAR,32'h004);

        fork

            begin

                expect_tx(8'hA5,rate);

            end

            begin

                wr_reg(TX_DATA,32'hA5);

            end

            begin

                send_rx(8'h3C,rate);

            end

        join

        wait_idle();

        rd_check(RX_DATA,32'h3C);

        rx_frames++;

        rd_check(ERROR_STATUS,0);

        rd_check(IRQ_STATUS,32'h004,32'h004);

        if (irq !== 1'b1)
            $fatal(1,"TX COMPLETION IRQ MISSING");

        wr_reg(IRQ_CLEAR,32'h004);

        if (irq !== 1'b0)
            $fatal(1,"IRQ CLEAR FAILURE");

        rate_checks++;

        $display("BIDIRECTIONAL RATE PASS: %0d",rate);

    endtask

    initial begin
        wait(start === 1'b1);

        repeat (5) @(negedge PCLK);

        PRESETn = 1;

        repeat (10) @(negedge PCLK);

        rd_check(VERSION,32'h00010002);

        rd_check(BAUD_ACTIVE,115200);

        wr_reg(CONTROL,0);

        wr_reg(IRQ_ENABLE,32'h004);

        $display("RESET AND REGISTER ACCESS PASS");

        // Five practical baud rates.

        verify_rate(9600);
        verify_rate(57600);
        verify_rate(115200);
        verify_rate(230400);
        verify_rate(1000000);

        // Invalid baud values must not alter active baud.

        wr_reg(BAUD_CONFIG,0,1);
        invalid_rejections++;

        wr_reg(BAUD_CONFIG,6250001,1);
        invalid_rejections++;

        wr_reg(BAUD_CONFIG,32'hFFFFFFFF,1);
        invalid_rejections++;

        rd_check(BAUD_ACTIVE,1000000);

        // Read-only register protection.

        wr_reg(BAUD_ACTIVE,9600,1);
        wr_reg(BAUD_STATUS,1,1);

        rd_check(BAUD_ACTIVE,1000000);

        $display("INVALID CONFIGURATION PROTECTION PASS");

        // Attempt a baud update during active TX.

        wait_idle();

        wr_reg(BAUD_CONFIG,115200);

        fork

            begin

                expect_tx(8'h55,115200);

            end

            begin

                wr_reg(TX_DATA,32'h55);

                wait (tx_serial === 1'b0);

                rd_check(BAUD_STATUS,0,1);

                wr_reg(BAUD_CONFIG,9600,1);

                busy_rejections++;

                rd_check(BAUD_ACTIVE,115200);

            end

        join

        wait_idle();

        $display("ACTIVE TX BAUD PROTECTION PASS");

        // Attempt a baud update during active RX.

        fork

            begin

                send_rx(8'hC3,115200);

            end

            begin

                wait (rx_serial === 1'b0);

                #3000;

                rd_check(BAUD_STATUS,0,1);

                wr_reg(BAUD_CONFIG,9600,1);

                busy_rejections++;

                rd_check(BAUD_ACTIVE,115200);

            end

        join

        wait_idle();

        rd_check(RX_DATA,32'hC3);

        rx_frames++;

        rd_check(ERROR_STATUS,0);

        $display("ACTIVE RX BAUD PROTECTION PASS");

        // Successful update after activity stops.

        verify_rate(9600);

        // Reset must restore original configuration.

        @(negedge PCLK);

        PRESETn = 0;

        repeat (5) @(negedge PCLK);

        PRESETn = 1;

        repeat (10) @(negedge PCLK);

        rd_check(BAUD_ACTIVE,115200);
        rd_check(IRQ_ENABLE,0);
        rd_check(ERROR_STATUS,0);

        if (rate_checks != 6 ||
            tx_frames != 7 ||
            rx_frames != 7 ||
            invalid_rejections != 3 ||
            busy_rejections != 2 ||
            expected_errors != 7)
            $fatal(1,"FINAL SCOREBOARD COUNT FAILURE");

        $display("====================================");
        $display("PROGRAMMABLE APB UART FINAL SUMMARY");

        $display("Bidirectional rate tests: %0d / 6",
                 rate_checks);

        $display("TX verified frames: %0d",tx_frames);
        $display("RX verified frames: %0d",rx_frames);

        $display("Invalid baud rejections: %0d",
                 invalid_rejections);

        $display("Busy-state rejections: %0d",
                 busy_rejections);

        $display("APB transactions: %0d",transactions);

        $display("Expected APB errors: %0d",
                 expected_errors);

        $display("Reset recovery: PASS");

        $display("PROGRAMMABLE APB UART REGRESSION: PASS");
        $display("====================================");

        
        @(negedge PCLK);

        PRESETn = 0;
        PSEL = 0;
        PENABLE = 0;
        done = 1;


    end

    initial begin
        wait(start === 1'b1);

        #50000000;

        if (!done) $fatal(1,"INTEGRATED REGRESSION TIMEOUT");

    end

endmodule

