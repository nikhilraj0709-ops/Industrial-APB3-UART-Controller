`timescale 1ns/1ps

module uart_release_apb_sva_tb;

    integer assertion_hits [0:9];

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

        for (int i=0;i<10;i++) begin
            $display("PATCH_APB_SVA ID=%0d HITS=%0d",i+1,assertion_hits[i]);
            if (assertion_hits[i]==0) $fatal(1,"APB assertion antecedent uncovered: %0d",i+1);
        end
        $display("PATCH_APB_SVA: 10/10 ACTIVE");
        $finish;

    end

    initial begin

        #200ms;

        $fatal(1,"UNIFIED GLOBAL WATCHDOG TIMEOUT");

    end


    
    
    localparam logic [11:0] TX_DATA = 12'h000, RX_DATA = 12'h004;
    
    initial for (int i=0;i<10;i++) assertion_hits[i]=0;
    A01_ACCESS_SELECT: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PENABLE |-> PSEL
    ) else $fatal(1,"A01_ACCESS_SELECT FAILED");
    always @(posedge PCLK) if (PRESETn && (PENABLE)) assertion_hits[0]++;
    A02_SETUP_ACCESS: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && !PENABLE
        |=> PSEL && PENABLE &&
        $stable({PADDR,PWRITE,PWDATA})
    ) else $fatal(1,"A02_SETUP_ACCESS FAILED");
    always @(posedge PCLK) if (PRESETn && (PSEL && !PENABLE)) assertion_hits[1]++;
    A03_WAIT_STABILITY: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE && !PREADY
        |=> PSEL && PENABLE &&
        $stable({PADDR,PWRITE,PWDATA})
    ) else $fatal(1,"A03_WAIT_STABILITY FAILED");
    always @(posedge PCLK) if (PRESETn && (PSEL && PENABLE && !PREADY)) assertion_hits[2]++;
    A04_ACCESS_END: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE && PREADY
        |=> !PENABLE
    ) else $fatal(1,"A04_ACCESS_END FAILED");
    always @(posedge PCLK) if (PRESETn && (PSEL && PENABLE && PREADY)) assertion_hits[3]++;
    A05_ERROR_RESPONSE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSLVERR |-> PSEL && PENABLE && PREADY
    ) else $fatal(1,"A05_ERROR_RESPONSE FAILED");
    always @(posedge PCLK) if (PRESETn && (PSLVERR)) assertion_hits[4]++;
    A06_TX_HANDSHAKE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        dut.tx_valid && dut.tx_ready
        |-> PSEL && PENABLE && PREADY &&
            PWRITE && !PSLVERR &&
            PADDR == TX_DATA
    ) else $fatal(1,"A06_TX_HANDSHAKE FAILED");
    always @(posedge PCLK) if (PRESETn && (dut.tx_valid && dut.tx_ready)) assertion_hits[5]++;
    A07_RX_HANDSHAKE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        dut.rx_ready
        |-> PSEL && PENABLE && PREADY &&
            !PWRITE && !PSLVERR &&
            PADDR == RX_DATA && dut.rx_valid
    ) else $fatal(1,"A07_RX_HANDSHAKE FAILED");
    always @(posedge PCLK) if (PRESETn && (dut.rx_ready)) assertion_hits[6]++;
    A08_SETUP_NO_SIDE_EFFECT: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && !PENABLE
        |-> !dut.tx_valid && !dut.rx_ready
    ) else $fatal(1,"A08_SETUP_NO_SIDE_EFFECT FAILED");
    always @(posedge PCLK) if (PRESETn && (PSEL && !PENABLE)) assertion_hits[7]++;
    A09_NO_UNKNOWN_RESPONSE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE
        |-> !$isunknown({PREADY,PSLVERR,PRDATA})
    ) else $fatal(1,"A09_NO_UNKNOWN_RESPONSE FAILED");
    always @(posedge PCLK) if (PRESETn && (PSEL && PENABLE)) assertion_hits[8]++;
    A10_WAIT_ADDRESS: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE && !PREADY
        |-> PWRITE && PADDR == TX_DATA
    ) else $fatal(1,"A10_WAIT_ADDRESS FAILED");
    always @(posedge PCLK) if (PRESETn && (PSEL && PENABLE && !PREADY)) assertion_hits[9]++;
endmodule

