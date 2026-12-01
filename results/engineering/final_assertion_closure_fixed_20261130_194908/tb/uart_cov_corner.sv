`timescale 1ns / 1ps

module uart_cov_corner (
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


    localparam logic [11:0]
        STATUS      = 12'h00C,
        FIFO_STATUS = 12'h010;

    int format_checks = 0;
    int queued_checks = 0;
    int low_line_checks = 0;
    int burst_checks = 0;

    // Independent serial stimulus supporting
    // parity and programmable stop-bit counts.

    task automatic send_formatted_rx(
        input logic [7:0] value,
        input int unsigned rate,
        input logic [1:0] parity_mode,
        input bit two_stop
    );

        real period;
        bit parity_value;

        period = 1.0e9 / rate;

        parity_value = ^value;

        if (parity_mode == 2'b10)
            parity_value = ~parity_value;

        @(negedge PCLK);

        rx_serial = 0;

        #(period);

        for (int i=0; i<8; i++) begin

            rx_serial = value[i];

            #(period);

        end

        if (parity_mode == 2'b01 ||
            parity_mode == 2'b10) begin

            rx_serial = parity_value;

            #(period);

        end

        rx_serial = 1;

        #(period);

        if (two_stop)
            #(period);

        repeat (30) @(negedge PCLK);

    endtask


    // Independent TX frame decoder.

    task automatic expect_formatted_tx(
        input logic [7:0] expected,
        input int unsigned rate,
        input logic [1:0] parity_mode,
        input bit two_stop
    );

        real period;

        logic [7:0] actual;

        bit parity_value;

        period = 1.0e9 / rate;

        parity_value = ^expected;

        if (parity_mode == 2'b10)
            parity_value = ~parity_value;

        @(negedge tx_serial);

        #(period/2.0);

        if (tx_serial !== 0)
            $fatal(1,"FORMAT START BIT FAILURE");

        for (int i=0; i<8; i++) begin

            #(period);

            actual[i] = tx_serial;

        end

        if (actual !== expected)
            $fatal(1,
                "FORMAT TX DATA FAILURE exp=%h got=%h",
                expected,actual
            );

        if (parity_mode == 2'b01 ||
            parity_mode == 2'b10) begin

            #(period);

            if (tx_serial !== parity_value)
                $fatal(1,"FORMAT PARITY FAILURE");

        end

        #(period);

        if (tx_serial !== 1)
            $fatal(1,"FIRST STOP BIT FAILURE");

        if (two_stop) begin

            #(period);

            if (tx_serial !== 1)
                $fatal(1,"SECOND STOP BIT FAILURE");

        end

        tx_frames++;

    endtask


    // Change configuration and verify full-duplex
    // traffic using the selected frame format.

    task automatic verify_format(
        input int unsigned rate,
        input logic [1:0] parity_mode,
        input bit two_stop
    );

        logic [31:0] control_value;

        control_value = 0;

        control_value[1:0] = parity_mode;

        control_value[2] = two_stop;

        control_value[4:3] = parity_mode;

        control_value[5] = two_stop;

        wait_idle();

        wr_reg(BAUD_CONFIG,rate);

        rd_check(BAUD_ACTIVE,rate);

        wr_reg(CONTROL,control_value);

        rd_check(CONTROL,control_value);

        wr_reg(IRQ_CLEAR,32'h7FF);

        fork

            begin

                expect_formatted_tx(
                    8'h96,rate,
                    parity_mode,two_stop
                );

            end

            begin

                wr_reg(TX_DATA,32'h96);

            end

            begin

                send_formatted_rx(
                    8'h69,rate,
                    parity_mode,two_stop
                );

            end

        join

        wait_idle();

        rd_check(RX_DATA,32'h69);

        rx_frames++;

        rd_check(ERROR_STATUS,0);

        rd_check(IRQ_STATUS,32'h004,32'h004);

        if (irq !== 1'b1)
            $fatal(1,"FORMAT TX IRQ FAILURE");

        wr_reg(IRQ_CLEAR,32'h004);

        if (irq !== 1'b0)
            $fatal(1,"FORMAT IRQ CLEAR FAILURE");

        format_checks++;

        $display(
            "FORMAT PASS: rate=%0d parity=%0d stops=%0d",
            rate,parity_mode,two_stop+1
        );

    endtask


    // Verify queued TX protection and burst integrity.

    task automatic verify_queued_burst(
        input int unsigned rate,
        input int unsigned requested_rate
    );

        wait_idle();

        wr_reg(BAUD_CONFIG,rate);

        wr_reg(CONTROL,0);

        wr_reg(IRQ_CLEAR,32'h7FF);

        fork

            begin

                for (int i=0; i<8; i++) begin

                    expect_tx(
                        8'(i+8'h40),rate
                    );

                end

            end

            begin

                // Fill part of the TX FIFO.

                for (int i=0; i<8; i++) begin

                    wr_reg(
                        TX_DATA,32'(i+8'h40)
                    );

                end

                if (uart_release_apb_sva_tb.dut.tx_fifo_empty !== 0)
                    $fatal(1,"TX QUEUE NOT ESTABLISHED");

                rd_check(BAUD_STATUS,0,1);

                wr_reg(
                    BAUD_CONFIG,requested_rate,1
                );

                rd_check(BAUD_ACTIVE,rate);

                queued_checks++;

            end

        join

        wait_idle();

        rd_check(FIFO_STATUS,0,32'h0000FFFF);

        rd_check(ERROR_STATUS,0);

        rd_check(IRQ_STATUS,32'h004,32'h004);

        // New baud rate must become available
        // after the complete TX queue drains.

        wr_reg(BAUD_CONFIG,requested_rate);

        rd_check(BAUD_ACTIVE,requested_rate);

        burst_checks++;

        $display(
            "QUEUED BURST PASS: rate=%0d next=%0d",
            rate,requested_rate
        );

    endtask


    initial begin
        wait(start === 1'b1);

        repeat (5) @(negedge PCLK);

        PRESETn = 1;

        repeat (10) @(negedge PCLK);

        rd_check(VERSION,32'h00010002);

        rd_check(BAUD_ACTIVE,115200);

        wr_reg(IRQ_ENABLE,32'h004);

        // Three baud rates x three parity settings
        // x two stop-bit settings = 18 combinations.

        for (int p=0; p<3; p++) begin

            for (int s=0; s<2; s++) begin

                verify_format(
                    57600,2'(p),1'(s)
                );

                verify_format(
                    230400,2'(p),1'(s)
                );

                verify_format(
                    1000000,2'(p),1'(s)
                );

            end

        end

        $display("FORMAT CROSS REGRESSION PASS");

        // Test queued frames across two rate changes.

        verify_queued_burst(115200,230400);

        verify_queued_burst(230400,1000000);

        $display("QUEUED TX PROTECTION PASS");

        // RX line held low must block configuration.

        wait_idle();

        @(negedge PCLK);

        rx_serial = 0;

        repeat (10) @(negedge PCLK);

        rd_check(BAUD_STATUS,0,1);

        wr_reg(BAUD_CONFIG,9600,1);

        rd_check(BAUD_ACTIVE,1000000);

        low_line_checks++;

        $display("RX LOW-LINE PROTECTION PASS");

        // Reset during the low-line condition.

        @(negedge PCLK);

        PRESETn = 0;

        rx_serial = 1;

        repeat (5) @(negedge PCLK);

        PRESETn = 1;

        repeat (10) @(negedge PCLK);

        rd_check(BAUD_ACTIVE,115200);

        rd_check(IRQ_ENABLE,0);

        rd_check(ERROR_STATUS,0);

        rd_check(FIFO_STATUS,0);

        rd_check(CONTROL,0);

        // Validate the final scoreboard.

        if (format_checks != 18 ||
            queued_checks != 2 ||
            burst_checks != 2 ||
            low_line_checks != 1 ||
            tx_frames != 34 ||
            rx_frames != 18 ||
            expected_errors != 3)

            $fatal(1,
                "FINAL CORNER CASE SCOREBOARD FAILURE"
            );

        $display("====================================");

        $display("PROGRAMMABLE UART FINAL CORNER SUMMARY");

        $display("Format cross checks: %0d / 18",
                 format_checks);

        $display("Queued TX protection: %0d / 2",
                 queued_checks);

        $display("Burst integrity checks: %0d / 2",
                 burst_checks);

        $display("RX low-line protection: %0d / 1",
                 low_line_checks);

        $display("TX verified frames: %0d",tx_frames);

        $display("RX verified frames: %0d",rx_frames);

        $display("APB transactions: %0d",transactions);

        $display("Expected APB errors: %0d",
                 expected_errors);

        $display("Reset recovery: PASS");

        $display("PROGRAMMABLE UART CORNER TESTS: PASS");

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

        if (!done) $fatal(1,"CORNER REGRESSION TIMEOUT");

    end

endmodule


