`timescale 1ns/1ps

module uart_native_unified_tb;

    logic PCLK = 0;

    always #5 PCLK = ~PCLK;

    logic [3:0] start = 0;

    wire [3:0] done;

    wire [48:0] requests [0:3];

    integer active = 0;

    wire [48:0] selected_request =
        requests[active];

    wire PRESETn;
    wire PSEL;
    wire PENABLE;
    wire PWRITE;

    wire [11:0] PADDR;

    wire [31:0] PWDATA;

    wire rx_serial;

    assign {
        PRESETn,
        PSEL,
        PENABLE,
        PWRITE,
        PADDR,
        PWDATA,
        rx_serial
    } = selected_request;

    wire [31:0] PRDATA;

    wire PREADY;
    wire PSLVERR;
    wire tx_serial;
    wire irq;

    // The only UART DUT in the elaborated design.

    uart_apb_irq_prog dut (
        .PCLK(PCLK),
        .PRESETn(PRESETn),
        .PSEL(PSEL),
        .PENABLE(PENABLE),
        .PWRITE(PWRITE),
        .PADDR(PADDR),
        .PWDATA(PWDATA),
        .PRDATA(PRDATA),
        .PREADY(PREADY),
        .PSLVERR(PSLVERR),
        .tx_serial(tx_serial),
        .rx_serial(rx_serial),
        .irq(irq)
    );

    uart_cov_functional scenario0 (
        .PCLK(PCLK),
        .start(start[0]),
        .done(done[0]),
        .PRDATA(PRDATA),
        .PREADY(PREADY),
        .PSLVERR(PSLVERR),
        .tx_serial(tx_serial),
        .irq(irq),
        .request_bus(requests[0])
    );

    uart_cov_corner scenario1 (
        .PCLK(PCLK),
        .start(start[1]),
        .done(done[1]),
        .PRDATA(PRDATA),
        .PREADY(PREADY),
        .PSLVERR(PSLVERR),
        .tx_serial(tx_serial),
        .irq(irq),
        .request_bus(requests[1])
    );

    uart_cov_targeted scenario2 (
        .PCLK(PCLK),
        .start(start[2]),
        .done(done[2]),
        .PRDATA(PRDATA),
        .PREADY(PREADY),
        .PSLVERR(PSLVERR),
        .tx_serial(tx_serial),
        .irq(irq),
        .request_bus(requests[2])
    );

    uart_cov_safety scenario3 (
        .PCLK(PCLK & start[3]),
        .start(start[3]),
        .done(done[3]),
        .PRDATA(PRDATA),
        .PREADY(PREADY),
        .PSLVERR(PSLVERR),
        .tx_serial(tx_serial),
        .irq(irq),
        .request_bus(requests[3])
    );

    integer completed = 0;

    initial begin

        $display("======================================");

        $display("UNIFIED NATIVE UART COVERAGE");

        $display("SINGLE SHARED UART DUT");

        $display("======================================");

        for (int i=0; i<4; i++) begin

            @(negedge PCLK);

            active = i;

            repeat(10) @(negedge PCLK);

            #1;

            $display("UNIFIED_PHASE_START: %0d",i);

            start[i] = 1;

            wait(done[i] === 1'b1);

            completed++;

            start[i] = 0;

            $display("UNIFIED_PHASE_PASS: %0d",i);

            repeat(10) @(negedge PCLK);

        end

        if (completed != 4)
            $fatal(1,"INCOMPLETE UNIFIED REGRESSION");

        $display("======================================");

        $display("UNIFIED PHASES: 4/4 PASS");

        $display("UNIFIED NATIVE REGRESSION: PASS");

        $display("======================================");

        $finish;

    end

    initial begin

        #200ms;

        $fatal(1,"UNIFIED GLOBAL WATCHDOG TIMEOUT");

    end

endmodule

