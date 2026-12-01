`timescale 1ns / 1ps

module uart_apb_tb;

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

    initial begin

        int base_wait;
        int base_tx;
        int base_rx;

        logic [31:0] result;
        logic [31:0] configuration;

        logic [1:0] mode;
        logic stops;

        $display("APB UART DIRECTED REGRESSION");

        repeat (5) @(negedge PCLK);

        PRESETn = 1;

        repeat (5) @(negedge PCLK);

        // Test 1: Reset and register defaults

        apb_read_check(CONTROL,0,'1,0);
        apb_read_check(ERROR_STATUS,0,'1,0);
        apb_read_check(FIFO_STATUS,0,'1,0);

        apb_read_check(
            VERSION,32'h00010000,'1,0
        );

        apb_read_check(
            STATUS,32'h00001550,'1,0
        );

        pass_case("Reset and register defaults");

        // Test 2: All 64 configuration values

        for (int i = 0; i < 64; i++) begin

            apb_write(CONTROL,32'(i),0);

            apb_read_check(
                CONTROL,32'(i),'1,0
            );

        end

        // Upper reserved bits must read zero.

        apb_write(CONTROL,32'hFFFFFFC0,0);
        apb_read_check(CONTROL,0,'1,0);

        pass_case("CONTROL register exhaustive read/write");

        // Test 3: Illegal accesses

        apb_read_check(TX_DATA,0,'1,1);

        apb_write(RX_DATA,32'hAA,1);
        apb_write(STATUS,32'hFFFFFFFF,1);
        apb_write(FIFO_STATUS,32'hFFFFFFFF,1);
        apb_write(VERSION,32'hFFFFFFFF,1);

        apb_read_check(12'h001,0,'1,1);
        apb_write(12'h002,32'hAA,1);

        apb_read_check(12'hFFC,0,'1,1);
        apb_write(12'hFFC,32'hAA,1);

        apb_read_check(12'h018,0,'1,1);
        apb_read_check(12'h01C,0,'1,1);
        apb_read_check(12'h020,0,'1,1);

        apb_read_check(CONTROL,0,'1,0);
        apb_read_check(FIFO_STATUS,0,'1,0);

        pass_case("Illegal and unaligned accesses");

        // Test 4: Empty RX read

        apb_read_check(RX_DATA,0,'1,1);

        pass_case("Empty RX slave error");

        // Test 5: TX burst with per-frame configuration
        // and APB wait states.

        base_wait = wait_cycles;
        base_tx = tx_register_writes;

        fork

            begin

                for (int i = 0; i < 32; i++) begin

                    mode = 2'(i%3);
                    stops = 1'(i%2);

                    configuration = 0;
                    configuration[1:0] = mode;
                    configuration[2] = stops;

                    apb_write(CONTROL,configuration,0);

                    apb_write(
                        TX_DATA,32'(i+32),0
                    );

                end

            end

            begin

                for (int i = 0; i < 32; i++)

                    expect_tx(
                        8'(i+32),
                        2'(i%3),
                        1'(i%2)
                    );

            end

        join

        wait (!dut.tx_busy);

        repeat (5) @(negedge PCLK);

        if (tx_register_writes-base_tx != 32 ||
            tx_frames_verified != 32 ||
            wait_cycles-base_wait == 0)

            $fatal(1, "TX BURST ACCOUNTING FAILED");

        apb_read_check(FIFO_STATUS,0,'1,0);

        pass_case("TX burst and APB wait states");

        // Test 6: RX FIFO fill and ordered read

        apb_write(CONTROL,0,0);

        base_rx = rx_register_reads;

        for (int i = 0; i < DEPTH; i++)

            send_rx(8'(i+64),0,0,0,0);

        apb_read_check(
            FIFO_STATUS,32'h00100000,'1,0
        );

        apb_read_check(
            STATUS,32'h00002020,32'h00002020,0
        );

        for (int i = 0; i < DEPTH; i++) begin

            apb_read_check(
                RX_DATA,32'(i+64),'1,0
            );

            rx_frames_verified++;

        end

        if (rx_register_reads-base_rx != DEPTH)
            $fatal(1, "RX ACCOUNTING FAILED");

        apb_read_check(FIFO_STATUS,0,'1,0);

        pass_case("RX FIFO occupancy and ordered reads");

        // Test 7: Sticky parity and framing errors

        // RX even parity.

        apb_write(CONTROL,32'h00000008,0);

        send_rx(8'hA5,1,0,1,0);

        apb_read_check(ERROR_STATUS,1,'1,0);
        apb_read_check(ERROR_STATUS,1,'1,0);

        // RX no parity.

        apb_write(CONTROL,0,0);

        send_rx(8'h00,0,0,0,1);

        apb_read_check(ERROR_STATUS,3,'1,0);
        apb_read_check(FIFO_STATUS,0,'1,0);

        apb_read_check(
            STATUS,32'h00004000,32'h00004000,0
        );

        pass_case("Sticky parity and framing errors");

        // Test 8: Selective write-one-to-clear

        apb_write(ERROR_STATUS,0,0);
        apb_read_check(ERROR_STATUS,3,'1,0);

        apb_write(ERROR_STATUS,1,0);
        apb_read_check(ERROR_STATUS,2,'1,0);

        apb_write(ERROR_STATUS,2,0);
        apb_read_check(ERROR_STATUS,0,'1,0);

        apb_read_check(STATUS,0,32'h00004000,0);

        pass_case("Selective W1C error clearing");

        // Test 9: False start and recovery

        @(negedge PCLK);

        rx_serial = 0;

        #(BIT_PERIOD/4.0);

        rx_serial = 1;

        #(2.0*BIT_PERIOD);

        apb_read_check(ERROR_STATUS,8,'1,0);

        apb_write(ERROR_STATUS,8,0);

        apb_read_check(ERROR_STATUS,0,'1,0);

        send_rx(8'h69,0,0,0,0);

        apb_read_check(RX_DATA,32'h69,'1,0);

        rx_frames_verified++;

        pass_case("False start rejection and recovery");

        // Test 10: RX overrun and elastic storage

        for (int i = 0; i < DEPTH+2; i++)

            send_rx(8'(i+128),0,0,0,0);

        apb_read_check(ERROR_STATUS,4,'1,0);

        apb_read_check(
            FIFO_STATUS,32'h00100000,'1,0
        );

        apb_read_check(
            STATUS,32'h00000800,32'h00000800,0
        );

        for (int i = 0; i < DEPTH+1; i++) begin

            apb_read_check(
                RX_DATA,32'(i+128),'1,0
            );

            rx_frames_verified++;

        end

        apb_read_check(RX_DATA,0,'1,1);

        apb_write(ERROR_STATUS,4,0);

        apb_read_check(ERROR_STATUS,0,'1,0);

        pass_case("RX overrun and pending-byte ordering");

        // Test 11: Independent full-duplex communication

        apb_write(CONTROL,32'h0000002D,0);

        // TX even parity, two stop bits.
        // RX even parity, two stop bits.

        fork

            apb_write(TX_DATA,32'h96,0);

            expect_tx(8'h96,1,1);

            send_rx(8'hA6,1,1,0,0);

        join

        apb_read_check(RX_DATA,32'hA6,'1,0);

        rx_frames_verified++;

        wait (!dut.tx_busy);

        pass_case("APB full-duplex communication");

        // Test 12: Reset with unread receive data
        // and non-default configuration.

        send_rx(8'hC3,1,1,0,0);

        @(negedge PCLK);

        PRESETn = 0;

        repeat (5) @(negedge PCLK);

        PRESETn = 1;

        repeat (5) @(negedge PCLK);

        apb_read_check(CONTROL,0,'1,0);
        apb_read_check(FIFO_STATUS,0,'1,0);
        apb_read_check(ERROR_STATUS,0,'1,0);

        apb_read_check(
            VERSION,32'h00010000,'1,0
        );

        apb_read_check(RX_DATA,0,'1,1);

        pass_case("Reset register and FIFO recovery");

        // Final transaction accounting.

        repeat (5) @(negedge PCLK);

        if (passed != 12 ||
            tx_frames_verified != 33 ||
            rx_frames_verified != 35 ||
            tx_enqueue_count != tx_register_writes ||
            rx_dequeue_count != rx_register_reads ||
            tx_register_writes != 33 ||
            rx_register_reads != 35 ||
            apb_errors != 15 ||
            wait_cycles == 0)

            $fatal(1, "FINAL APB ACCOUNTING FAILED");

        $display("====================================");
        $display("APB UART FINAL SUMMARY");
        $display("Directed tests: %0d / 12",passed);
        $display("APB reads: %0d",apb_reads);
        $display("APB writes: %0d",apb_writes);
        $display("Expected slave errors: %0d",apb_errors);
        $display("APB wait cycles: %0d",wait_cycles);
        $display("TX verified frames: %0d",tx_frames_verified);
        $display("RX verified frames: %0d",rx_frames_verified);
        $display("TX enqueue count: %0d",tx_enqueue_count);
        $display("RX dequeue count: %0d",rx_dequeue_count);
        $display("APB UART DIRECTED TESTS: PASS");
        $display("====================================");

        $finish;

    end

    initial begin

        #20000000;

        $fatal(1, "APB REGRESSION TIMEOUT");

    end

endmodule
