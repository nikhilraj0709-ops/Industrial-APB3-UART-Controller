`timescale 1ns / 1ps

module uart_apb_toggle_tb;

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


    // Independent four-state transition monitor.

    localparam int N = 26;

    wire [N-1:0] observed = {

        dut.error_status_reg[3:0],
        dut.error_events[3:0],
        dut.error_clear_mask[4:0],
        dut.tx_done,
        dut.rx_error,
        dut.tx_fifo_count,
        dut.rx_fifo_count,
        dut.tx_backpressure

    };

    logic [N-1:0] previous = 'x;

    bit [N-1:0] rise_seen = '0;
    bit [N-1:0] fall_seen = '0;

    bit audit_enable = 0;

    int unexpected_fifo_errors = 0;

    // Sample before the active clock edge updates
    // the sequential DUT state.

    always @(posedge PCLK) begin

        if (PRESETn && audit_enable) begin

            if ($isunknown(observed))
                $fatal(1,"UNKNOWN AUDITED SIGNAL");

            for (int k = 0; k < N; k++) begin

                if (previous[k] === 1'b0 &&
                    observed[k] === 1'b1)

                    rise_seen[k] = 1'b1;

                if (previous[k] === 1'b1 &&
                    observed[k] === 1'b0)

                    fall_seen[k] = 1'b1;

            end

            previous = observed;

            if (dut.fifo_internal_error !== 0)
                unexpected_fifo_errors++;

        end

    end

    initial begin

        $display("APB INDEPENDENT TOGGLE AUDIT");

        repeat (5) @(negedge PCLK);

        PRESETn = 1;

        repeat (5) @(negedge PCLK);

        audit_enable = 1;

        apb_write(CONTROL,0,0);

        // Phase 1:
        // Fill TX FIFO, generate backpressure,
        // drain all queued frames.

        fork

            begin

                for (int i = 0; i < 18; i++)

                    apb_write(TX_DATA,32'(i),0);

            end

            begin

                for (int i = 0; i < 18; i++)

                    expect_tx(8'(i),0,0);

            end

        join

        wait (!dut.tx_busy);

        repeat (5) @(negedge PCLK);

        if (tx_frames_verified != 18 ||
            tx_enqueue_count != 18 ||
            wait_cycles == 0)

            $fatal(1,"TX TOGGLE STIMULUS FAILED");

        apb_read_check(FIFO_STATUS,0,'1,0);

        $display("TX OCCUPANCY AND BACKPRESSURE PASS");

        // Phase 2:
        // Fill RX FIFO and additional pending
        // storage, then generate a real overrun.

        for (int i = 0; i < DEPTH+2; i++)

            send_rx(8'(i+64),0,0,0,0);

        apb_read_check(ERROR_STATUS,4,'1,0);

        apb_read_check(
            FIFO_STATUS,32'h00100000,'1,0
        );

        for (int i = 0; i < DEPTH+1; i++) begin

            apb_read_check(
                RX_DATA,32'(i+64),'1,0
            );

            rx_frames_verified++;

        end

        apb_read_check(FIFO_STATUS,0,'1,0);

        apb_write(ERROR_STATUS,4,0);

        apb_read_check(ERROR_STATUS,0,'1,0);

        $display("RX OCCUPANCY AND OVERRUN PASS");

        // Phase 3: Natural parity error.

        apb_write(CONTROL,32'h08,0);

        send_rx(8'hA5,1,0,1,0);

        apb_read_check(ERROR_STATUS,1,'1,0);

        apb_write(ERROR_STATUS,1,0);

        apb_read_check(ERROR_STATUS,0,'1,0);

        $display("NATURAL PARITY ERROR PASS");

        // Phase 4: Natural framing error.

        apb_write(CONTROL,0,0);

        send_rx(8'h00,0,0,0,1);

        apb_read_check(ERROR_STATUS,2,'1,0);

        apb_write(ERROR_STATUS,2,0);

        apb_read_check(ERROR_STATUS,0,'1,0);

        $display("NATURAL FRAMING ERROR PASS");

        // Phase 5: Natural false start.

        @(negedge PCLK);

        rx_serial = 0;

        #(BIT_PERIOD/4.0);

        rx_serial = 1;

        #(2.0*BIT_PERIOD);

        apb_read_check(ERROR_STATUS,8,'1,0);

        apb_write(ERROR_STATUS,8,0);

        apb_read_check(ERROR_STATUS,0,'1,0);

        $display("NATURAL FALSE START PASS");

        // Phase 6:
        // Exercise every software clear-mask bit.
        // No internal hardware fault is injected.

        apb_write(ERROR_STATUS,32'h1F,0);

        apb_read_check(ERROR_STATUS,0,'1,0);

        // Verify communication after errors.

        send_rx(8'h96,0,0,0,0);

        apb_read_check(RX_DATA,32'h96,'1,0);

        rx_frames_verified++;

        repeat (10) @(negedge PCLK);

        audit_enable = 0;

        if (unexpected_fifo_errors != 0 ||
            apb_errors != 0 ||
            tx_frames_verified != 18 ||
            rx_frames_verified != 18 ||
            tx_enqueue_count != tx_register_writes ||
            rx_dequeue_count != rx_register_reads)

            $fatal(1,"TOGGLE AUDIT ACCOUNTING FAILED");

        $display("====================================");

        $display("APB TOGGLE AUDIT FINAL SUMMARY");

        $display("Target bits: %0d",N);

        $display("Rising mask: %h",rise_seen);
        $display("Falling mask: %h",fall_seen);

        $display("Rising transitions: %0d / %0d",
            $countones(rise_seen),N);

        $display("Falling transitions: %0d / %0d",
            $countones(fall_seen),N);

        $display("Total transitions: %0d / %0d",
            $countones(rise_seen)+
            $countones(fall_seen),2*N);

        $display("TX verified frames: %0d",
            tx_frames_verified);

        $display("RX verified frames: %0d",
            rx_frames_verified);

        $display("Unexpected FIFO errors: %0d",
            unexpected_fifo_errors);

        $display("APB slave errors: %0d",
            apb_errors);

        if (rise_seen !== {N{1'b1}} ||
            fall_seen !== {N{1'b1}})

            $fatal(1,"TARGET TOGGLE COVERAGE INCOMPLETE");

        $display("APB INDEPENDENT TOGGLE AUDIT: PASS");

        $display("====================================");

        $finish;

    end

    initial begin

        #10000000;

        $fatal(1,"APB TOGGLE AUDIT TIMEOUT");

    end

endmodule

