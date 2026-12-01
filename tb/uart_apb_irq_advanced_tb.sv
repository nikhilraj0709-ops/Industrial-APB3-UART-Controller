`timescale 1ns / 1ps

module uart_apb_irq_advanced_tb;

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


    bit [10:0] priority_seen = 0;

    bit [63:0] control_seen = 0;

    int collision_checks = 0;

    int stall_checks = 0;

    // Independent APB wait-state stability monitor.

    A09_WAIT_STABILITY:
    assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE && !PREADY
        |=>
        PSEL && PENABLE &&
        $stable({PADDR,PWRITE,PWDATA})
    )
    else $error("A09: APB controls changed during wait");

    always @(posedge PCLK) begin

        if (PRESETn &&
            PSEL && PENABLE && !PREADY)

            stall_checks++;

        // Verify actual collision on the APB
        // completion edge.

        if (PRESETn &&
            PSEL && PENABLE &&
            PREADY && PWRITE && !PSLVERR &&
            PADDR == IRQ_CLEAR &&
            (|(dut.u_irq_controller.event_sources &
               PWDATA[10:0])))

            collision_checks++;

    end

    // Inject events at their sequential RTL
    // source registers, not aggregate wires.

    task automatic inject_event(input int id);

        case (id)

            2: force
                dut.u_buffered.u_uart_core.u_tx.tx_done
                = 1'b1;

            6: force
                dut.u_buffered.u_uart_core.u_rx.parity_error
                = 1'b1;

            7: force
                dut.u_buffered.u_uart_core.u_rx.framing_error
                = 1'b1;

            8: force
                dut.u_buffered.u_uart_core.u_rx.overrun_error
                = 1'b1;

            9: force
                dut.u_buffered.u_uart_core.u_rx.false_start
                = 1'b1;

            default:
                $fatal(1,"INVALID EVENT INJECTION");

        endcase

    endtask

    task automatic release_event(input int id);

        case (id)

            2: release
                dut.u_buffered.u_uart_core.u_tx.tx_done;

            6: release
                dut.u_buffered.u_uart_core.u_rx.parity_error;

            7: release
                dut.u_buffered.u_uart_core.u_rx.framing_error;

            8: release
                dut.u_buffered.u_uart_core.u_rx.overrun_error;

            9: release
                dut.u_buffered.u_uart_core.u_rx.false_start;

            default:
                $fatal(1,"INVALID EVENT RELEASE");

        endcase

    endtask

    task automatic verify_priority(input int id);

        logic [31:0] imask;

        int previous_collisions;

        imask = 32'b1 << id;

        apb_write(IRQ_ENABLE,0);

        apb_write(IRQ_CLEAR,32'h7FF);

        apb_write(ERROR_STATUS,32'h1F);

        apb_read_check(
            IRQ_STATUS,0,32'h7C4
        );

        apb_write(IRQ_ENABLE,imask);

        check_irq(0);

        previous_collisions = collision_checks;

        // Hardware event remains asserted across
        // the software W1C completion edge.

        @(negedge PCLK);

        inject_event(id);

        apb_write(IRQ_CLEAR,imask);

        if (collision_checks !=
            previous_collisions + 1)

            $fatal(1,
                "SET/CLEAR COLLISION NOT OBSERVED");

        apb_read_check(
            IRQ_STATUS,imask,32'h7C4
        );

        check_irq(1);

        @(negedge PCLK);

        release_event(id);

        repeat (4) @(negedge PCLK);

        if (dut.u_irq_controller.event_sources[id]
            !== 1'b0)

            $fatal(1,"EVENT RELEASE RECOVERY FAILED");

        // Sticky event must survive source release.

        apb_read_check(
            IRQ_STATUS,imask,32'h7C4
        );

        check_irq(1);

        // Clear only after hardware event is inactive.

        apb_write(IRQ_CLEAR,imask);

        apb_read_check(
            IRQ_STATUS,0,32'h7C4
        );

        check_irq(0);

        apb_write(ERROR_STATUS,32'h1F);

        apb_read_check(ERROR_STATUS,0);

        priority_seen[id] = 1;

        priority_checks++;

        $display(
            "HARDWARE PRIORITY SOURCE %0d PASS",id
        );

    endtask

    initial begin

        logic [31:0] pattern;

        $display("APB IRQ ADVANCED REGRESSION");

        reset_uart();

        // Phase 1: Legacy CONTROL compatibility.

        for (int i = 0; i < 64; i++) begin

            pattern = 32'(i);

            apb_write(CONTROL,pattern);

            apb_read_check(CONTROL,pattern);

            apb_read_check(IRQ_ENABLE,0);

            control_seen[i] = 1;

        end

        apb_write(CONTROL,0);

        apb_read_check(VERSION,32'h00010001);

        $display("CONTROL COMPATIBILITY PASS");

        // Phase 2: Remaining hardware priority cases.

        verify_priority(2);
        verify_priority(6);
        verify_priority(7);
        verify_priority(8);
        verify_priority(9);

        if (priority_seen !== 11'h3C4 ||
            priority_checks != 5 ||
            collision_checks != 5)

            $fatal(1,"PRIORITY ACCOUNTING FAILURE");

        $display("ALL REMAINING PRIORITY CASES PASS");

        reset_uart();

        // Phase 3: TX FIFO saturation.
        // 32 frames exceed FIFO capacity.

        apb_write(CONTROL,0);

        apb_write(IRQ_ENABLE,4);

        fork

            begin

                for (int i = 0; i < 32; i++)

                    apb_write(
                        TX_DATA,
                        32'((i * 73 + 19) & 255)
                    );

            end

            begin

                for (int i = 0; i < 32; i++)

                    expect_tx(
                        8'((i * 73 + 19) & 255)
                    );

            end

        join

        wait (!dut.tx_busy);

        repeat (5) @(negedge PCLK);

        if (tx_frames != 32 ||
            wait_cycles == 0 ||
            stall_checks != wait_cycles)

            $fatal(1,"TX WAIT-STATE STRESS FAILED");

        apb_read_check(FIFO_STATUS,0);

        apb_read_check(IRQ_STATUS,7);

        apb_read_check(ERROR_STATUS,0);

        check_irq(1);

        apb_write(IRQ_CLEAR,4);

        apb_read_check(IRQ_STATUS,3);

        check_irq(0);

        $display("TX WAIT-STATE STRESS PASS");

        // Phase 4: Reset with a pending sticky IRQ.

        apb_write(IRQ_ENABLE,4);

        fork

            apb_write(TX_DATA,32'hA5);

            expect_tx(8'hA5);

        join

        wait (!dut.tx_busy);

        repeat (5) @(negedge PCLK);

        check_irq(1);

        reset_uart();

        apb_read_check(IRQ_ENABLE,0);

        apb_read_check(IRQ_STATUS,3);

        apb_read_check(ERROR_STATUS,0);

        check_irq(0);

        // Post-reset receive interrupt.

        apb_write(IRQ_ENABLE,8);

        send_rx(8'h96);

        check_irq(1);

        apb_read_check(RX_DATA,32'h96);

        rx_frames++;

        check_irq(0);

        $display("ADVANCED RESET RECOVERY PASS");

        if (control_seen !== {64{1'b1}} ||
            tx_frames != 33 ||
            rx_frames != 1 ||
            expected_slave_errors != 0)

            $fatal(1,"ADVANCED ACCOUNTING FAILURE");

        repeat (10) @(negedge PCLK);

        $display("====================================");

        $display("APB IRQ ADVANCED FINAL SUMMARY");

        $display("CONTROL configurations: %0d / 64",
            $countones(control_seen));

        $display("Hardware priority checks: %0d / 5",
            priority_checks);

        $display("Observed set-clear collisions: %0d",
            collision_checks);

        $display("Priority source mask: %h",
            priority_seen);

        $display("TX verified frames: %0d",tx_frames);

        $display("RX verified frames: %0d",rx_frames);

        $display("APB transactions: %0d",transactions);

        $display("APB wait cycles: %0d",wait_cycles);

        $display("APB stall checks: %0d",stall_checks);

        $display("APB slave errors: %0d",
            expected_slave_errors);

        $display("Reset and recovery: PASS");

        $display("APB IRQ ADVANCED TESTS: PASS");

        $display("====================================");

        $finish;

    end

    initial begin

        #20000000;

        $fatal(1,"ADVANCED IRQ TIMEOUT");

    end

endmodule

