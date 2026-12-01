`timescale 1ns / 1ps

module uart_apb_advanced_fixed_tb;

    localparam real BIT_PERIOD = 1.0e9 / 115200.0;

    localparam int DEPTH = 16;

    localparam logic [11:0] TX_DATA     = 12'h000;
    localparam logic [11:0] RX_DATA     = 12'h004;
    localparam logic [11:0] CONTROL     = 12'h008;
    localparam logic [11:0] STATUS      = 12'h00C;
    localparam logic [11:0] FIFO_STATUS = 12'h010;
    localparam logic [11:0] ERROR_STATUS= 12'h014;
    localparam logic [11:0] VERSION     = 12'h024;

    logic PCLK = 0;
    logic PRESETn = 0;

    always #5 PCLK = ~PCLK;

    logic [11:0] PADDR = 0;

    logic PSEL = 0;
    logic PENABLE = 0;
    logic PWRITE = 0;

    logic [31:0] PWDATA = 0;
    logic [31:0] PRDATA;

    logic PREADY;
    logic PSLVERR;

    logic tx_serial;
    logic rx_serial = 1;

    uart_apb dut (.*);

    int passed = 0;

    int apb_reads = 0;
    int apb_writes = 0;
    int apb_errors = 0;
    int wait_cycles = 0;

    int tx_register_writes = 0;
    int rx_register_reads = 0;

    int tx_frames_verified = 0;
    int rx_frames_verified = 0;

    int tx_enqueue_count = 0;
    int rx_dequeue_count = 0;

    // -------------------------------------
    // APB transaction monitor
    // -------------------------------------

    always @(posedge PCLK) begin

        if (PRESETn) begin

            if (PSEL && PENABLE && !PREADY)
                wait_cycles++;

            if (PSEL && PENABLE && PREADY) begin

                if (PWRITE)
                    apb_writes++;
                else
                    apb_reads++;

                if (PSLVERR)
                    apb_errors++;

                if (!PSLVERR) begin

                    if (PWRITE && PADDR == TX_DATA)
                        tx_register_writes++;

                    if (!PWRITE && PADDR == RX_DATA)
                        rx_register_reads++;

                end

            end

            if (dut.tx_valid && dut.tx_ready)
                tx_enqueue_count++;

            if (dut.rx_valid && dut.rx_ready)
                rx_dequeue_count++;

            if (dut.fifo_internal_error !== 0)
                $fatal(1, "INTERNAL FIFO ERROR");

        end

    end

    // -------------------------------------
    // Protocol assertions
    // -------------------------------------

    A01_ACCESS_SELECT: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PENABLE |-> PSEL
    ) else $error("A01: Access without select");

    A02_SETUP_ACCESS: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && !PENABLE
        |=> PSEL && PENABLE &&
        $stable({PADDR,PWRITE,PWDATA})
    ) else $error("A02: Invalid setup to access");

    A03_WAIT_STABILITY: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE && !PREADY
        |=> PSEL && PENABLE &&
        $stable({PADDR,PWRITE,PWDATA})
    ) else $error("A03: APB wait stability");

    A04_ACCESS_END: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE && PREADY
        |=> !PENABLE
    ) else $error("A04: Missing next setup or idle");

    A05_ERROR_RESPONSE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSLVERR |-> PSEL && PENABLE && PREADY
    ) else $error("A05: Invalid slave error");

    A06_TX_HANDSHAKE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        dut.tx_valid && dut.tx_ready
        |-> PSEL && PENABLE && PREADY &&
            PWRITE && !PSLVERR &&
            PADDR == TX_DATA
    ) else $error("A06: Illegal TX enqueue");

    A07_RX_HANDSHAKE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        dut.rx_ready
        |-> PSEL && PENABLE && PREADY &&
            !PWRITE && !PSLVERR &&
            PADDR == RX_DATA && dut.rx_valid
    ) else $error("A07: Illegal RX dequeue");

    A08_SETUP_NO_SIDE_EFFECT: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && !PENABLE
        |-> !dut.tx_valid && !dut.rx_ready
    ) else $error("A08: Setup phase side effect");

    A09_NO_UNKNOWN_RESPONSE: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE
        |-> !$isunknown({PREADY,PSLVERR,PRDATA})
    ) else $error("A09: Unknown APB response");

    A10_WAIT_ADDRESS: assert property (
        @(posedge PCLK) disable iff (!PRESETn)
        PSEL && PENABLE && !PREADY
        |-> PWRITE && PADDR == TX_DATA
    ) else $error("A10: Unexpected APB wait");

    // -------------------------------------
    // APB master transaction driver
    // -------------------------------------

    task automatic apb_transfer(
        input logic write_enable,
        input logic [11:0] address,
        input logic [31:0] write_data,
        input logic expected_error,
        output logic [31:0] read_data
    );

        int timeout_cycles;

        timeout_cycles = 0;

        // Setup phase

        @(negedge PCLK);

        PSEL = 1;
        PENABLE = 0;
        PWRITE = write_enable;
        PADDR = address;
        PWDATA = write_data;

        // Access phase

        @(negedge PCLK);

        PENABLE = 1;

        forever begin

            @(posedge PCLK);

            if (PREADY === 1'b1) begin

                if (PSLVERR !== expected_error)

                    $fatal(1,
                        "APB RESPONSE ERROR ADDR=%h EXPECTED=%b ACTUAL=%b",
                        address,expected_error,PSLVERR);

                read_data = PRDATA;

                break;

            end

            timeout_cycles++;

            if (timeout_cycles > 20000)
                $fatal(1, "APB TRANSFER TIMEOUT");

        end

        @(negedge PCLK);

        PENABLE = 0;
        PSEL = 0;

    endtask

    task automatic apb_write(
        input logic [11:0] address,
        input logic [31:0] value,
        input logic expected_error
    );

        logic [31:0] unused;

        apb_transfer(
            1,address,value,expected_error,unused
        );

    endtask

    task automatic apb_read_check(
        input logic [11:0] address,
        input logic [31:0] expected_value,
        input logic [31:0] mask,
        input logic expected_error
    );

        logic [31:0] actual;

        apb_transfer(
            0,address,0,expected_error,actual
        );

        if ((actual & mask) !==
            (expected_value & mask))

            $fatal(1,
                "REGISTER MISMATCH ADDR=%h EXPECTED=%h ACTUAL=%h MASK=%h",
                address,expected_value,actual,mask);

    endtask

    task automatic pass_case(input string name);

        passed++;

        $display("TEST %0d PASS: %s",passed,name);

    endtask

    // -------------------------------------
    // Independent serial reference
    // -------------------------------------

    function automatic logic parity_model(
        input logic [7:0] value,
        input logic [1:0] mode
    );

        int ones;

        ones = 0;

        for (int i = 0; i < 8; i++)

            if (value[i])
                ones++;

        parity_model = (ones % 2) != 0;

        if (mode == 2)
            parity_model = !parity_model;

    endfunction

    task automatic expect_tx(
        input logic [7:0] value,
        input logic [1:0] mode,
        input logic stops
    );

        logic [7:0] decoded;

        @(negedge tx_serial);

        #(BIT_PERIOD/2.0);

        if (tx_serial !== 0)
            $fatal(1, "INVALID TX START");

        for (int i = 0; i < 8; i++) begin

            #(BIT_PERIOD);

            decoded[i] = tx_serial;

        end

        if (decoded !== value)

            $fatal(1,
                "SERIAL TX MISMATCH EXPECTED=%h ACTUAL=%h",
                value,decoded);

        if (mode == 1 || mode == 2) begin

            #(BIT_PERIOD);

            if (tx_serial !== parity_model(value,mode))
                $fatal(1, "TX PARITY ERROR");

        end

        #(BIT_PERIOD);

        if (tx_serial !== 1)
            $fatal(1, "TX STOP ERROR");

        if (stops) begin

            #(BIT_PERIOD);

            if (tx_serial !== 1)
                $fatal(1, "TX SECOND STOP ERROR");

        end

        tx_frames_verified++;

    endtask

    task automatic send_rx(
        input logic [7:0] value,
        input logic [1:0] mode,
        input logic stops,
        input logic bad_parity,
        input logic bad_stop
    );

        @(negedge PCLK);

        rx_serial = 0;

        #(BIT_PERIOD);

        for (int i = 0; i < 8; i++) begin

            rx_serial = value[i];

            #(BIT_PERIOD);

        end

        if (mode == 1 || mode == 2) begin

            rx_serial =
                parity_model(value,mode) ^ bad_parity;

            #(BIT_PERIOD);

        end

        rx_serial = !bad_stop;

        #(BIT_PERIOD);

        if (stops)
            #(BIT_PERIOD);

        rx_serial = 1;

        #(BIT_PERIOD);

    endtask

    // -------------------------------------
    // Directed regression
    // -------------------------------------


    int back_to_back_count = 0;
    int priority_checks = 0;
    int reset_abort_checks = 0;

    // True back-to-back APB transfers.
    // PSEL remains high between transfers.

    task automatic test_back_to_back;

        logic [31:0] expected;

        for (int i = 0; i < 128; i++) begin

            @(negedge PCLK);

            PSEL = 1;
            PENABLE = 0;
            PADDR = CONTROL;

            if ((i % 2) == 0) begin

                PWRITE = 1;
                PWDATA = 32'(i/2);

                expected = PWDATA;

            end else begin

                PWRITE = 0;
                PWDATA = 0;

            end

            @(negedge PCLK);

            PENABLE = 1;

            @(posedge PCLK);

            if (PREADY !== 1'b1 ||
                PSLVERR !== 1'b0)

                $fatal(1, "BACK-TO-BACK RESPONSE ERROR");

            if (!PWRITE && PRDATA !== expected)

                $fatal(1, "BACK-TO-BACK DATA ERROR");

            back_to_back_count++;

        end

        @(negedge PCLK);

        PSEL = 0;
        PENABLE = 0;

    endtask

    // Targeted hardware-event injection.
    // Verify simultaneous hardware set and W1C.

    task automatic test_error_priority;

        for (int i = 0; i < 5; i++) begin

            apb_write(ERROR_STATUS,32'h1F,0);

            apb_read_check(ERROR_STATUS,0,'1,0);

            @(negedge PCLK);

            PSEL = 1;
            PENABLE = 0;
            PWRITE = 1;
            PADDR = ERROR_STATUS;

            PWDATA = 32'h1F;

            @(negedge PCLK);

            PENABLE = 1;

            case (i)

                0: force dut.error_events = 5'b00001;
                1: force dut.error_events = 5'b00010;
                2: force dut.error_events = 5'b00100;
                3: force dut.error_events = 5'b01000;
                4: force dut.error_events = 5'b10000;

            endcase

            @(posedge PCLK);

            if (PREADY !== 1'b1 ||
                PSLVERR !== 1'b0)

                $fatal(1, "W1C PRIORITY ACCESS FAILED");

            #1;

            if (dut.error_status_reg !== (5'b00001 << i))

                $fatal(1, "HARDWARE SET PRIORITY FAILED");

            force dut.error_events = 5'b00000;

            #1;

            release dut.error_events;

            #1;

            if (dut.error_events !== 5'b00000)
                $fatal(1, "EVENT RELEASE FAILED");

            $display(
                "ERROR BIT %0d INJECTION RELEASE PASS",
                i
            );

            @(negedge PCLK);

            PSEL = 0;
            PENABLE = 0;

            apb_read_check(
                ERROR_STATUS,
                32'h1 << i,
                '1,
                0
            );

            apb_write(ERROR_STATUS,32'h1 << i,0);

            apb_read_check(ERROR_STATUS,0,'1,0);

            priority_checks++;

            $display(
                "ERROR BIT %0d SET/W1C PRIORITY PASS",
                i
            );

        end

    endtask

    // Reset while an APB TX write is stalled.

    task automatic test_stalled_reset;

        int base_enqueue;
        int base_writes;

        apb_write(CONTROL,0,0);

        // One active TX frame plus 16 queued frames.

        for (int i = 0; i < DEPTH+1; i++)

            apb_write(TX_DATA,32'(i+64),0);

        if (dut.tx_fifo_full !== 1'b1 ||
            dut.tx_ready !== 1'b0 ||
            dut.tx_busy !== 1'b1)

            $fatal(1, "STALL RESET PRECONDITION FAILED");

        base_enqueue = tx_enqueue_count;
        base_writes = tx_register_writes;

        @(negedge PCLK);

        PSEL = 1;
        PENABLE = 0;
        PWRITE = 1;
        PADDR = TX_DATA;
        PWDATA = 32'hEE;

        @(negedge PCLK);

        PENABLE = 1;

        repeat (8) begin

            @(posedge PCLK);

            if (PREADY !== 1'b0 ||
                PSLVERR !== 1'b0)

                $fatal(1, "EXPECTED TX WAIT STATE");

        end

        if (tx_enqueue_count != base_enqueue ||
            tx_register_writes != base_writes)

            $fatal(1, "STALLED WRITE INCORRECTLY ACCEPTED");

        @(negedge PCLK);

        PRESETn = 0;

        PSEL = 0;
        PENABLE = 0;

        repeat (5) @(negedge PCLK);

        if (dut.tx_fifo_count !== 0 ||
            dut.rx_fifo_count !== 0 ||
            dut.tx_busy !== 0 ||
            tx_serial !== 1)

            $fatal(1, "STALLED TRANSACTION RESET FAILED");

        PRESETn = 1;

        repeat (5) @(negedge PCLK);

        apb_read_check(CONTROL,0,'1,0);
        apb_read_check(FIFO_STATUS,0,'1,0);
        apb_read_check(ERROR_STATUS,0,'1,0);
        apb_read_check(STATUS,32'h1550,'1,0);

        if (tx_enqueue_count != base_enqueue ||
            tx_register_writes != base_writes)

            $fatal(1, "ABORTED WRITE REAPPEARED");

        reset_abort_checks++;

    endtask

    initial begin

        int base_tx;
        int base_rx;

        $display("APB UART ADVANCED REGRESSION");

        repeat (5) @(negedge PCLK);

        PRESETn = 1;

        repeat (5) @(negedge PCLK);

        test_back_to_back();

        pass_case("128 true back-to-back APB transfers");

        test_error_priority();

        pass_case("Five hardware-set W1C priority cases");

        test_stalled_reset();

        pass_case("Reset abort during stalled APB write");

        // Verify independent TX/RX recovery after reset.

        base_tx = tx_register_writes;
        base_rx = rx_register_reads;

        fork

            apb_write(TX_DATA,32'hA5,0);

            expect_tx(8'hA5,0,0);

            send_rx(8'h5A,0,0,0,0);

        join

        apb_read_check(RX_DATA,32'h5A,'1,0);

        rx_frames_verified++;

        wait (!dut.tx_busy);

        repeat (5) @(negedge PCLK);

        if (tx_register_writes-base_tx != 1 ||
            rx_register_reads-base_rx != 1 ||
            tx_frames_verified != 1 ||
            rx_frames_verified != 1)

            $fatal(1, "POST-RESET RECOVERY FAILED");

        apb_read_check(FIFO_STATUS,0,'1,0);
        apb_read_check(ERROR_STATUS,0,'1,0);

        pass_case("Post-reset APB and serial recovery");

        if (passed != 4 ||
            back_to_back_count != 128 ||
            priority_checks != 5 ||
            reset_abort_checks != 1 ||
            apb_errors != 0 ||
            tx_enqueue_count != tx_register_writes ||
            rx_dequeue_count != rx_register_reads)

            $fatal(1, "ADVANCED APB ACCOUNTING FAILED");

        $display("====================================");

        $display("APB ADVANCED FINAL SUMMARY");

        $display("Advanced cases: %0d / 4",passed);

        $display("Back-to-back transfers: %0d / 128",
            back_to_back_count);

        $display("Hardware set priority: %0d / 5",
            priority_checks);

        $display("Stalled reset abort: %0d / 1",
            reset_abort_checks);

        $display("Post-reset TX frames: %0d",
            tx_frames_verified);

        $display("Post-reset RX frames: %0d",
            rx_frames_verified);

        $display("APB reads: %0d",apb_reads);
        $display("APB writes: %0d",apb_writes);
        $display("APB wait cycles: %0d",wait_cycles);
        $display("Slave errors: %0d",apb_errors);

        $display("APB UART ADVANCED TESTS: PASS");

        $display("====================================");

        $finish;

    end

    initial begin

        #5000000;

        $fatal(1, "ADVANCED APB TIMEOUT");

    end

endmodule


