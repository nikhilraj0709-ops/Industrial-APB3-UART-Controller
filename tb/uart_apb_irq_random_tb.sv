`timescale 1ns / 1ps

module uart_apb_irq_random_tb;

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


    localparam int RANDOM_CASES = 512;
    localparam int SERIAL_CASES = 72;

    logic [31:0] rng = 32'hB71A93E5;

    logic [10:0] model_enable = 0;
    logic [10:0] model_sticky = 0;

    logic [4:0] model_errors = 0;

    logic [10:0] model_status;
    logic [10:0] model_pending;

    int unsigned model_checks = 0;
    int unsigned random_cases = 0;

    bit [15:0] operation_cross = 0;
    bit [35:0] format_cross = 0;

    bit [33:0] rise_seen = 0;
    bit [33:0] fall_seen = 0;

    logic [33:0] previous_outputs;
    logic [33:0] current_outputs;

    bit previous_valid = 0;

    // Reproducible xorshift random generator.

    function automatic logic [31:0] next_random();

        rng = rng ^ (rng << 13);
        rng = rng ^ (rng >> 17);
        rng = rng ^ (rng << 5);

        return rng;

    endfunction

    // Independent bit-by-bit IRQ reference model.

    function automatic bit is_sticky_event(
        input int id
    );

        case (id)

            2,6,7,8,9,10:
                return 1;

            default:
                return 0;

        endcase

    endfunction

    function automatic logic [10:0]
        sample_sources();

        logic [10:0] value;

        value[0] = dut.tx_fifo_empty;
        value[1] = dut.tx_fifo_almost_empty;
        value[2] = dut.tx_done;

        value[3] = dut.rx_valid;
        value[4] = dut.rx_fifo_almost_full;
        value[5] = dut.rx_fifo_full;

        value[6] = dut.parity_error;
        value[7] = dut.framing_error;
        value[8] = dut.overrun_error;
        value[9] = dut.false_start;

        value[10] = dut.fifo_internal_error;

        return value;

    endfunction

    // Reference model uses raw source signals and
    // independently decoded APB completion edges.

    always @(posedge PCLK) begin : reference_model

        logic [10:0] sources;
        logic [10:0] clear_bits;

        logic [4:0] raw_errors;
        logic [4:0] error_clear;

        bit completed_write;

        sources = sample_sources();

        raw_errors = sources[10:6];

        clear_bits = 0;
        error_clear = 0;

        completed_write =

            PRESETn &&
            PSEL && PENABLE &&
            PREADY && PWRITE &&
            !PSLVERR;

        if (!PRESETn) begin

            model_enable = 0;
            model_sticky = 0;
            model_errors = 0;

            previous_valid = 0;

        end else begin

            // Independently validate APB register
            // readback before sequential updates.

            if (PSEL && PENABLE &&
                PREADY && !PWRITE && !PSLVERR) begin

                case (PADDR)

                    IRQ_ENABLE:

                        if (PRDATA !==
                            {21'b0,model_enable})

                            $fatal(1,
                                "MODEL ENABLE READ FAILURE");

                    IRQ_STATUS: begin

                        for (int i=0; i<11; i++)

                            model_status[i] =
                                is_sticky_event(i)
                                ? model_sticky[i]
                                : sources[i];

                        if (PRDATA !==
                            {21'b0,model_status})

                            $fatal(1,
                                "MODEL STATUS READ FAILURE");

                    end

                    ERROR_STATUS:

                        if (PRDATA !==
                            {27'b0,model_errors})

                            $fatal(1,
                                "MODEL ERROR READ FAILURE");

                    default: begin
                    end

                endcase

            end

            if (completed_write) begin

                case (PADDR)

                    IRQ_ENABLE:
                        model_enable = PWDATA[10:0];

                    IRQ_CLEAR:
                        clear_bits = PWDATA[10:0];

                    ERROR_STATUS:
                        error_clear = PWDATA[4:0];

                    default: begin
                    end

                endcase

            end

            for (int i=0; i<11; i++) begin

                if (is_sticky_event(i)) begin

                    if (sources[i])
                        model_sticky[i] = 1;

                    else if (clear_bits[i])
                        model_sticky[i] = 0;

                end else

                    model_sticky[i] = 0;

            end

            for (int i=0; i<5; i++) begin

                if (raw_errors[i])
                    model_errors[i] = 1;

                else if (error_clear[i])
                    model_errors[i] = 0;

            end

        end

        // Sample after RTL sequential updates.

        #1;

        sources = sample_sources();

        for (int i=0; i<11; i++)

            model_status[i] =
                is_sticky_event(i)
                ? model_sticky[i]
                : sources[i];

        model_pending = model_status & model_enable;

        if (dut.irq_enable !== model_enable ||
            dut.irq_status !== model_status ||
            dut.irq_pending !== model_pending ||
            dut.error_status_reg !== model_errors ||
            irq !== (PRESETn && (|model_pending)))

            $fatal(1,
                "IRQ REFERENCE MODEL MISMATCH TIME=%0t",
                $time);

        model_checks++;

        // Independent output transition monitoring.

        current_outputs = {
            dut.irq_enable,
            dut.irq_status,
            dut.irq_pending,
            irq
        };

        if (PRESETn) begin

            if (previous_valid) begin

                rise_seen |=
                    (~previous_outputs & current_outputs);

                fall_seen |=
                    (previous_outputs & ~current_outputs);

            end

            previous_outputs = current_outputs;
            previous_valid = 1;

        end

    end

    // ----------------------------------------
    // Configurable independent serial generator
    // ----------------------------------------

    task automatic random_send_rx(

        input logic [7:0] value,
        input int mode,
        input bit two_stops

    );

        bit parity_value;

        parity_value = (^value) ^ (mode == 2);

        @(negedge PCLK);

        rx_serial = 0;

        #(BIT_PERIOD);

        for (int i=0; i<8; i++) begin

            rx_serial = value[i];

            #(BIT_PERIOD);

        end

        if (mode != 0) begin

            rx_serial = parity_value;

            #(BIT_PERIOD);

        end

        rx_serial = 1;

        #(BIT_PERIOD);

        if (two_stops)

            #(BIT_PERIOD);

        repeat (20) @(negedge PCLK);

    endtask

    // Configurable independent TX serial checker.

    task automatic random_expect_tx(

        input logic [7:0] expected,
        input int mode,
        input bit two_stops

    );

        logic [7:0] actual;

        bit parity_value;

        parity_value = (^expected) ^ (mode == 2);

        @(negedge tx_serial);

        #(BIT_PERIOD/2.0);

        if (tx_serial !== 0)

            $fatal(1,"RANDOM TX START FAILURE");

        for (int i=0; i<8; i++) begin

            #(BIT_PERIOD);

            actual[i] = tx_serial;

        end

        if (mode != 0) begin

            #(BIT_PERIOD);

            if (tx_serial !== parity_value)

                $fatal(1,"RANDOM TX PARITY FAILURE");

        end

        #(BIT_PERIOD);

        if (tx_serial !== 1)

            $fatal(1,"RANDOM TX STOP FAILURE");

        if (two_stops) begin

            #(BIT_PERIOD);

            if (tx_serial !== 1)

                $fatal(1,
                    "RANDOM TX SECOND STOP FAILURE");

        end

        if (actual !== expected)

            $fatal(1,"RANDOM TX PAYLOAD FAILURE");

        tx_frames++;

    endtask

    // ----------------------------------------
    // Main randomized regression
    // ----------------------------------------

    initial begin

        logic [31:0] r;
        logic [31:0] mask_value;

        logic [31:0] unused;
        logic [31:0] config_word;

        logic [7:0] tx_value;
        logic [7:0] rx_value;

        int category;
        int operation;

        int tx_format;
        int rx_format;

        int tx_mode;
        int rx_mode;

        bit tx_stops;
        bit rx_stops;

        $display("APB IRQ RANDOMIZED REGRESSION");

        $display("RANDOM SEED: B71A93E5");

        reset_uart();

        // Stratified operation/mask-category cross
        // with randomized register values.

        for (int i=0; i<RANDOM_CASES; i++) begin

            r = next_random();

            category = i % 4;

            operation = (i / 4) % 4;

            case (category)

                0: mask_value = 0;

                1: mask_value =
                    (r & 32'h03B) | 32'h001;

                2: mask_value =
                    (r & 32'h7C4) | 32'h004;

                3: mask_value =
                    (r & 32'h7FF) | 32'h005;

            endcase

            apb_write(IRQ_ENABLE,mask_value);

            case (operation)

                0: apb_transfer(
                    0,IRQ_STATUS,0,0,unused
                );

                1: apb_read_check(
                    IRQ_ENABLE,mask_value
                );

                2: begin

                    r = next_random();

                    apb_write(IRQ_CLEAR,r);

                end

                3: begin

                    r = next_random();

                    if (r[0])

                        apb_write(IRQ_STATUS,r,1);

                    else

                        apb_read_check(
                            IRQ_CLEAR,0,
                            32'hFFFFFFFF,1
                        );

                end

            endcase

            operation_cross[
                operation*4+category
            ] = 1;

            random_cases++;

            if ((i % 128) == 127)

                reset_uart();

        end

        if (operation_cross !== 16'hFFFF)

            $fatal(1,
                "REGISTER CROSS COVERAGE INCOMPLETE");

        $display("RANDOM REGISTER SCENARIOS PASS");

        reset_uart();

        // All 36 TX/RX format pairs exercised twice.
        // Payloads and enable masks are randomized.

        for (int i=0; i<SERIAL_CASES; i++) begin

            tx_format = (i % 36) / 6;

            rx_format = i % 6;

            tx_mode = tx_format / 2;
            rx_mode = rx_format / 2;

            tx_stops = tx_format % 2;
            rx_stops = rx_format % 2;

            config_word = 0;

            config_word[1:0] = tx_mode[1:0];
            config_word[2] = tx_stops;

            config_word[4:3] = rx_mode[1:0];
            config_word[5] = rx_stops;

            r = next_random();

            tx_value = r[7:0];

            r = next_random();

            rx_value = r[7:0];

            r = next_random();

            mask_value = r & 32'h7FF;

            apb_write(CONTROL,config_word);

            apb_read_check(CONTROL,config_word);

            apb_write(IRQ_ENABLE,mask_value);

            apb_write(IRQ_CLEAR,32'h7FF);

            apb_read_check(ERROR_STATUS,0);

            fork

                apb_write(TX_DATA,{24'b0,tx_value});

                random_expect_tx(
                    tx_value,tx_mode,tx_stops
                );

                random_send_rx(
                    rx_value,rx_mode,rx_stops
                );

            join

            wait (dut.tx_busy === 1'b0);

            repeat (20) @(negedge PCLK);

            apb_read_check(
                IRQ_STATUS,32'hF
            );

            apb_read_check(
                RX_DATA,{24'b0,rx_value}
            );

            rx_frames++;

            apb_read_check(IRQ_STATUS,7);

            apb_read_check(ERROR_STATUS,0);

            apb_write(IRQ_CLEAR,4);

            apb_read_check(IRQ_STATUS,3);

            apb_read_check(FIFO_STATUS,0);

            format_cross[
                tx_format*6+rx_format
            ] = 1;

        end

        if (format_cross !== {36{1'b1}})

            $fatal(1,
                "SERIAL FORMAT CROSS INCOMPLETE");

        if (random_cases != RANDOM_CASES ||
            tx_frames != SERIAL_CASES ||
            rx_frames != SERIAL_CASES ||
            expected_slave_errors != 128)

            $fatal(1,"RANDOM ACCOUNTING FAILURE");

        apb_write(IRQ_ENABLE,0);

        check_irq(0);

        repeat (10) @(negedge PCLK);

        $display("====================================");

        $display("APB IRQ RANDOM FINAL SUMMARY");

        $display("Random seed: B71A93E5");

        $display("Random register scenarios: %0d",
            random_cases);

        $display("Operation cross bins: %0d / 16",
            $countones(operation_cross));

        $display("Serial format cross bins: %0d / 36",
            $countones(format_cross));

        $display("TX verified frames: %0d",tx_frames);

        $display("RX verified frames: %0d",rx_frames);

        $display("APB transactions: %0d",transactions);

        $display("Expected slave errors: %0d",
            expected_slave_errors);

        $display("Reference model checks: %0d",
            model_checks);

        $display("Output rising transitions: %0d / 34",
            $countones(rise_seen));

        $display("Output falling transitions: %0d / 34",
            $countones(fall_seen));

        $display("Output rise mask: %h",rise_seen);

        $display("Output fall mask: %h",fall_seen);

        $display("APB IRQ RANDOM TESTS: PASS");

        $display("====================================");

        $finish;

    end

    initial begin

        #30000000;

        $fatal(1,"RANDOM IRQ TEST TIMEOUT");

    end

endmodule

