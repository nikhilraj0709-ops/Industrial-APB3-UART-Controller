`timescale 1ns / 1ps

module uart_apb_irq_fixed_tb;

    localparam real BIT_PERIOD =
        1.0e9 / 115200.0;

    localparam int DEPTH = 16;

    localparam logic [11:0]
        TX_DATA      = 12'h000,
        RX_DATA      = 12'h004,
        CONTROL      = 12'h008,
        STATUS       = 12'h00C,
        FIFO_STATUS  = 12'h010,
        ERROR_STATUS = 12'h014,
        IRQ_ENABLE   = 12'h018,
        IRQ_STATUS   = 12'h01C,
        IRQ_CLEAR    = 12'h020,
        VERSION      = 12'h024;

    logic PCLK = 0;
    logic PRESETn = 0;

    always #5 PCLK = ~PCLK;

    logic [11:0] PADDR = 0;

    logic PSEL = 0;
    logic PENABLE = 0;
    logic PWRITE = 0;

    logic [31:0] PWDATA = 0;

    wire [31:0] PRDATA;

    wire PREADY;
    wire PSLVERR;

    wire tx_serial;
    logic rx_serial = 1;

    wire irq;

    uart_apb_irq dut (

        .PCLK(PCLK),
        .PRESETn(PRESETn),

        .PADDR(PADDR),
        .PSEL(PSEL),
        .PENABLE(PENABLE),
        .PWRITE(PWRITE),

        .PWDATA(PWDATA),
        .PRDATA(PRDATA),

        .PREADY(PREADY),
        .PSLVERR(PSLVERR),

        .tx_serial(tx_serial),
        .rx_serial(rx_serial),

        .irq(irq)

    );

    int transactions = 0;
    int expected_slave_errors = 0;
    int wait_cycles = 0;

    int tx_frames = 0;
    int rx_frames = 0;

    int enable_checks = 0;
    int priority_checks = 0;

    bit [10:0] source_seen = 0;

    bit [2047:0] mask_seen = 0;

    // ----------------------------------------
    // APB master transaction driver
    // ----------------------------------------

    task automatic apb_transfer(

        input bit wr,

        input logic [11:0] addr,

        input logic [31:0] data,

        input bit expected_error,

        output logic [31:0] result

    );

        int cycles;

        cycles = 0;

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

            if (PREADY !== 1'b1) begin

                wait_cycles++;

                cycles++;

                if (cycles > 200000)

                    $fatal(1,"APB WAIT TIMEOUT");

            end

        end while (PREADY !== 1'b1);

        result = PRDATA;

        if (PSLVERR !== expected_error)

            $fatal(1,

                "APB RESPONSE ERROR ADDR=%h EXPECTED=%b ACTUAL=%b",

                addr,expected_error,PSLVERR

            );

        transactions++;

        if (expected_error)
            expected_slave_errors++;

        @(negedge PCLK);

        PSEL = 0;
        PENABLE = 0;

    endtask

    task automatic apb_write(

        input logic [11:0] addr,

        input logic [31:0] data,

        input bit expected_error = 0

    );

        logic [31:0] unused;

        apb_transfer(
            1,addr,data,expected_error,unused
        );

    endtask

    task automatic apb_read_check(

        input logic [11:0] addr,

        input logic [31:0] expected,

        input logic [31:0] mask = 32'hFFFFFFFF,

        input bit expected_error = 0

    );

        logic [31:0] actual;

        apb_transfer(
            0,addr,0,expected_error,actual
        );

        if (!expected_error &&
            ((actual & mask) !== (expected & mask)))

            $fatal(1,

                "READ MISMATCH ADDR=%h EXPECTED=%h ACTUAL=%h MASK=%h",

                addr,expected,actual,mask

            );

    endtask

    task automatic check_irq(input bit expected);

        #1;

        if (irq !== expected)

            $fatal(1,

                "IRQ MISMATCH EXPECTED=%b ACTUAL=%b",

                expected,irq

            );

    endtask

    task automatic reset_uart;

        @(negedge PCLK);

        PRESETn = 0;

        PSEL = 0;
        PENABLE = 0;
        PWRITE = 0;
        PADDR = 0;
        PWDATA = 0;

        rx_serial = 1;

        repeat (5) @(negedge PCLK);

        check_irq(0);

        @(negedge PCLK);

        PRESETn = 1;

        repeat (5) @(negedge PCLK);

    endtask

    // ----------------------------------------
    // Independent serial stimulus
    // ----------------------------------------

    task automatic send_rx(

        input logic [7:0] value,

        input bit parity_enable = 0,

        input bit bad_parity = 0,

        input bit bad_stop = 0

    );

        bit p;

        p = ^value;

        @(negedge PCLK);

        rx_serial = 0;

        #(BIT_PERIOD);

        for (int i = 0; i < 8; i++) begin

            rx_serial = value[i];

            #(BIT_PERIOD);

        end

        if (parity_enable) begin

            rx_serial = p ^ bad_parity;

            #(BIT_PERIOD);

        end

        rx_serial = !bad_stop;

        #(BIT_PERIOD);

        rx_serial = 1;

        repeat (20) @(negedge PCLK);

    endtask

    // Independent 8N1 serial output checker.

    task automatic expect_tx(

        input logic [7:0] expected

    );

        logic [7:0] actual;

        @(negedge tx_serial);

        #(BIT_PERIOD/2.0);

        if (tx_serial !== 0)

            $fatal(1,"TX START BIT FAILURE");

        for (int i = 0; i < 8; i++) begin

            #(BIT_PERIOD);

            actual[i] = tx_serial;

        end

        #(BIT_PERIOD);

        if (tx_serial !== 1)

            $fatal(1,"TX STOP BIT FAILURE");

        if (actual !== expected)

            $fatal(1,

                "TX DATA MISMATCH EXPECTED=%h ACTUAL=%h",

                expected,actual

            );

        tx_frames++;

    endtask

    // ----------------------------------------
    // Sticky interrupt verification helper
    // ----------------------------------------

    task automatic check_error_interrupt(

        input int irq_bit,

        input int error_bit

    );

        logic [31:0] imask;

        logic [31:0] emask;

        imask = 32'b1 << irq_bit;
        emask = 32'b1 << error_bit;

        // Event captured while masked.

        apb_read_check(
            IRQ_STATUS,imask,32'h000007C4
        );

        apb_read_check(
            ERROR_STATUS,emask
        );

        check_irq(0);

        // Enable previously captured event.

        apb_write(IRQ_ENABLE,imask);

        check_irq(1);

        // Unrelated W1C bits must not clear it.

        apb_write(IRQ_CLEAR,32'h7FF & ~imask);

        apb_read_check(
            IRQ_STATUS,imask,imask
        );

        check_irq(1);

        // Clear legacy error status independently.

        apb_write(ERROR_STATUS,emask);

        apb_read_check(ERROR_STATUS,0);

        apb_read_check(
            IRQ_STATUS,imask,imask
        );

        check_irq(1);

        // Clear interrupt event.

        apb_write(IRQ_CLEAR,imask);

        apb_read_check(
            IRQ_STATUS,0,imask
        );

        check_irq(0);

        source_seen[irq_bit] = 1;

        apb_write(IRQ_ENABLE,0);

    endtask

    // ----------------------------------------
    // Continuous SystemVerilog assertions
    // ----------------------------------------

    A01_IRQ:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        irq == (|(dut.irq_status & dut.irq_enable))
    )
    else $error("A01: IRQ aggregation failure");

    A02_PENDING:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        dut.irq_pending ==
        (dut.irq_status & dut.irq_enable)
    )
    else $error("A02: Pending mask failure");

    A03_ENABLE_STROBE:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        dut.irq_enable_wr |->
        (PSEL && PENABLE && PWRITE &&
         PREADY && !PSLVERR &&
         PADDR == IRQ_ENABLE)
    )
    else $error("A03: Illegal IRQ enable write");

    A04_CLEAR_STROBE:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        dut.irq_clear_wr |->
        (PSEL && PENABLE && PWRITE &&
         PREADY && !PSLVERR &&
         PADDR == IRQ_CLEAR)
    )
    else $error("A04: Illegal IRQ clear write");

    A05_ENABLE_WRITE:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        dut.irq_enable_wr |=>
        dut.irq_enable == $past(PWDATA[10:0])
    )
    else $error("A05: IRQ enable update failure");

    A06_ENABLE_HOLD:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        !dut.irq_enable_wr |=>
        $stable(dut.irq_enable)
    )
    else $error("A06: Unauthorized enable update");

    A07_RESET:
    assert property (
        @(posedge PCLK)
        !PRESETn |=>
        (dut.irq_enable == 0 &&
         (dut.irq_status & 11'h7C4) == 0)
    )
    else $error("A07: IRQ reset failure");

    A08_KNOWN:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        !$isunknown({
            irq,dut.irq_enable,
            dut.irq_status,dut.irq_pending,
            PREADY,PSLVERR,PRDATA
        })
    )
    else $error("A08: Unknown APB IRQ output");

    // ----------------------------------------
    // Main directed regression
    // ----------------------------------------

    initial begin

        logic [31:0] pattern;

        $display("APB IRQ INTEGRATED REGRESSION");

        // PHASE 1: Reset and register permissions.

        reset_uart();

        apb_read_check(VERSION,32'h00010001);

        apb_read_check(CONTROL,0);

        apb_read_check(IRQ_ENABLE,0);

        apb_read_check(IRQ_STATUS,3);

        check_irq(0);

        apb_write(IRQ_STATUS,32'h7FF,1);

        apb_read_check(
            IRQ_CLEAR,0,32'hFFFFFFFF,1
        );

        apb_read_check(
            12'h028,0,32'hFFFFFFFF,1
        );

        apb_write(12'h028,32'hFFFFFFFF,1);

        apb_write(IRQ_ENABLE,32'hFFFFFFFF);

        apb_read_check(IRQ_ENABLE,32'h7FF);

        apb_write(IRQ_ENABLE,0);

        $display("IRQ REGISTER ACCESS PASS");

        // PHASE 2: Every possible enable mask.

        for (int i = 0; i < 2048; i++) begin

            pattern = 32'(i);

            apb_write(IRQ_ENABLE,pattern);

            apb_read_check(IRQ_ENABLE,pattern);

            check_irq(|(pattern & 32'h3));

            mask_seen[i] = 1;

            enable_checks++;

        end

        apb_write(IRQ_ENABLE,0);

        $display("EXHAUSTIVE APB ENABLE MASKS PASS");

        // PHASE 3: TX level and completion IRQ.

        apb_write(IRQ_ENABLE,1);

        check_irq(1);

        apb_write(IRQ_CLEAR,32'h7FF);

        check_irq(1);

        source_seen[0] = 1;

        apb_write(IRQ_ENABLE,2);

        check_irq(1);

        source_seen[1] = 1;

        fork

            begin

                for (int i = 0; i < DEPTH+1; i++)

                    apb_write(TX_DATA,32'(i));

                apb_read_check(
                    IRQ_STATUS,0,32'h3
                );

                check_irq(0);

                apb_read_check(
                    FIFO_STATUS,32'(DEPTH),
                    32'h0000FFFF
                );

            end

            begin

                for (int i = 0; i < DEPTH+1; i++)

                    expect_tx(8'(i));

            end

        join

        wait (!dut.tx_busy);

        repeat (5) @(negedge PCLK);

        apb_read_check(IRQ_STATUS,7);

        check_irq(1);

        apb_write(IRQ_ENABLE,4);

        check_irq(1);

        apb_write(IRQ_CLEAR,4);

        apb_read_check(IRQ_STATUS,3);

        check_irq(0);

        source_seen[2] = 1;

        apb_write(IRQ_ENABLE,0);

        $display("TX LEVEL AND COMPLETION IRQ PASS");

        // PHASE 4: RX data available and thresholds.

        apb_write(IRQ_ENABLE,8);

        send_rx(8'h40);

        apb_read_check(
            IRQ_STATUS,8,32'h38
        );

        check_irq(1);

        apb_write(IRQ_CLEAR,32'h7FF);

        check_irq(1);

        source_seen[3] = 1;

        for (int i = 1; i < DEPTH-1; i++)

            send_rx(8'(i+64));

        apb_write(IRQ_ENABLE,16);

        apb_read_check(
            IRQ_STATUS,32'h18,32'h38
        );

        check_irq(1);

        source_seen[4] = 1;

        send_rx(8'(DEPTH-1+64));

        apb_write(IRQ_ENABLE,32);

        apb_read_check(
            IRQ_STATUS,32'h38,32'h38
        );

        check_irq(1);

        source_seen[5] = 1;

        // Drain RX FIFO and check every byte.

        for (int i = 0; i < DEPTH; i++) begin

            apb_read_check(RX_DATA,32'(i+64));

            rx_frames++;

        end

        apb_read_check(
            IRQ_STATUS,0,32'h38
        );

        check_irq(0);

        apb_write(IRQ_ENABLE,0);

        $display("RX DATA AND THRESHOLD IRQ PASS");

        // PHASE 5: Natural parity error.

        apb_write(CONTROL,32'h08);

        send_rx(8'hA5,1,1,0);

        check_error_interrupt(6,0);

        $display("NATURAL PARITY IRQ PASS");

        // PHASE 6: Natural framing error.

        apb_write(CONTROL,0);

        send_rx(8'h00,0,0,1);

        check_error_interrupt(7,1);

        $display("NATURAL FRAMING IRQ PASS");

        // PHASE 7: Natural RX overrun.

        for (int i = 0; i < DEPTH+2; i++)

            send_rx(8'(i+32));

        check_error_interrupt(8,2);

        // Preserve the FIFO plus pending byte.

        for (int i = 0; i < DEPTH+1; i++) begin

            apb_read_check(RX_DATA,32'(i+32));

            rx_frames++;

        end

        apb_read_check(
            IRQ_STATUS,0,32'h38
        );

        $display("NATURAL OVERRUN IRQ PASS");

        // PHASE 8: Natural false start.

        @(negedge PCLK);

        rx_serial = 0;

        #(BIT_PERIOD/4.0);

        rx_serial = 1;

        #(BIT_PERIOD*2.0);

        check_error_interrupt(9,3);

        $display("NATURAL FALSE START IRQ PASS");

        // PHASE 9: Controlled internal FIFO event.
        // This is not a natural FIFO malfunction.

        @(negedge PCLK);

        force dut.u_buffered.u_tx_fifo.overflow = 1'b1;

        repeat (2) @(negedge PCLK);

        release dut.u_buffered.u_tx_fifo.overflow;

        repeat (3) @(negedge PCLK);

        if (dut.fifo_internal_error !== 1'b0 ||
            dut.u_buffered.u_tx_fifo.overflow !== 1'b0)

            $fatal(1,"FIFO INJECTION RELEASE FAILED");

        $display("FIFO INJECTION RELEASE RECOVERY PASS");

        repeat (3) @(negedge PCLK);

        check_error_interrupt(10,4);

        $display("INJECTED INTERNAL FIFO IRQ PASS");

        // PHASE 10:
        // Hardware set vs software clear priority.

        apb_write(IRQ_ENABLE,32'h400);

        @(negedge PCLK);

        force dut.u_buffered.u_tx_fifo.overflow = 1'b1;

        apb_write(IRQ_CLEAR,32'h400);

        apb_read_check(
            IRQ_STATUS,32'h400,32'h400
        );

        check_irq(1);

        priority_checks++;

        @(negedge PCLK);

        release dut.u_buffered.u_tx_fifo.overflow;

        repeat (3) @(negedge PCLK);

        if (dut.fifo_internal_error !== 1'b0 ||
            dut.u_buffered.u_tx_fifo.overflow !== 1'b0)

            $fatal(1,"FIFO INJECTION RELEASE FAILED");

        $display("FIFO INJECTION RELEASE RECOVERY PASS");

        repeat (3) @(negedge PCLK);

        apb_write(IRQ_CLEAR,32'h400);

        check_irq(0);

        apb_write(ERROR_STATUS,32'h10);

        $display("IRQ HARDWARE SET PRIORITY PASS");

        // PHASE 11: Reset with pending IRQ.

        apb_write(IRQ_ENABLE,8);

        send_rx(8'hC3);

        check_irq(1);

        reset_uart();

        apb_read_check(IRQ_ENABLE,0);

        apb_read_check(IRQ_STATUS,3);

        apb_read_check(ERROR_STATUS,0);

        apb_read_check(FIFO_STATUS,0);

        check_irq(0);

        // Post-reset communication.

        apb_write(IRQ_ENABLE,8);

        send_rx(8'h96);

        check_irq(1);

        apb_read_check(RX_DATA,32'h96);

        rx_frames++;

        check_irq(0);

        $display("IRQ RESET AND RECOVERY PASS");

        // Final accounting.

        if (source_seen !== 11'h7FF)

            $fatal(1,"INTERRUPT SOURCE COVERAGE INCOMPLETE");

        if (mask_seen !== {2048{1'b1}} ||
            enable_checks != 2048)

            $fatal(1,"ENABLE MASK COVERAGE INCOMPLETE");

        if (tx_frames != 17 ||
            rx_frames != 34 ||
            priority_checks != 1 ||
            expected_slave_errors != 4)

            $fatal(1,"FINAL ACCOUNTING FAILURE");

        repeat (10) @(negedge PCLK);

        $display("====================================");

        $display("APB IRQ DIRECTED FINAL SUMMARY");

        $display("Interrupt sources: %0d / 11",
            $countones(source_seen));

        $display("Natural interrupt sources: 10 / 10");

        $display("Injected interrupt sources: 1 / 1");

        $display("Enable masks: %0d / 2048",
            $countones(mask_seen));

        $display("TX verified frames: %0d",
            tx_frames);

        $display("RX verified frames: %0d",
            rx_frames);

        $display("Hardware priority checks: %0d",
            priority_checks);

        $display("APB transactions: %0d",
            transactions);

        $display("Expected slave errors: %0d",
            expected_slave_errors);

        $display("APB wait cycles: %0d",
            wait_cycles);

        $display("Reset and recovery: PASS");

        $display("APB IRQ DIRECTED TESTS: PASS");

        $display("====================================");

        $finish;

    end

    initial begin

        #20000000;

        $fatal(1,"APB IRQ DIRECTED TIMEOUT");

    end

endmodule


