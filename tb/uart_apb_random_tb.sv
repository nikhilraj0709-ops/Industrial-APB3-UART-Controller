`timescale 1ns / 1ps

module uart_apb_random_tb;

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


    localparam int REGISTER_TESTS = 2000;
    localparam int FRAME_TESTS = 128;

    int unsigned rng = 32'hA9C37521;

    logic [5:0] control_model = 0;

    bit [11:0] register_seen = 0;
    bit [35:0] format_seen = 0;

    int register_checks = 0;
    int format_checks = 0;

    int expected_slave_errors = 0;

    logic [7:0] tx_values [0:FRAME_TESTS-1];
    logic [7:0] rx_values [0:FRAME_TESTS-1];

    int tx_formats [0:FRAME_TESTS-1];
    int rx_formats [0:FRAME_TESTS-1];

    function automatic int unsigned next_random();

        rng = rng ^ (rng << 13);
        rng = rng ^ (rng >> 17);
        rng = rng ^ (rng << 5);

        return rng;

    endfunction

    // Register access functional coverage.

    covergroup register_cg
        with function sample(int scenario);

        option.per_instance = 1;

        access_scenario: coverpoint scenario {

            bins scenarios[] = {[0:11]};

        }

    endgroup

    register_cg register_cov = new();

    // Independent TX/RX format scenario cross.

    covergroup format_cg
        with function sample(int tf, int rf);

        option.per_instance = 1;

        tx_format: coverpoint tf {

            bins formats[] = {[0:5]};

        }

        rx_format: coverpoint rf {

            bins formats[] = {[0:5]};

        }

        format_cross: cross tx_format, rx_format;

    endgroup

    format_cg format_cov = new();

    task automatic test_register(
        input int scenario,
        input logic [31:0] value
    );

        logic [11:0] invalid_addr;

        // Keep invalid addresses outside
        // the implemented register range.

        invalid_addr = 12'h100 |
                       (value[11:0] & 12'h0FF);

        case (scenario)

            0: begin

                apb_write(CONTROL,value,0);

                control_model = value[5:0];

            end

            1: begin

                apb_read_check(
                    CONTROL,
                    {26'b0,control_model},
                    '1,0
                );

            end

            2: begin

                apb_read_check(
                    VERSION,
                    32'h00010000,
                    '1,0
                );

            end

            3: begin

                apb_read_check(
                    STATUS,
                    32'h00001550,
                    '1,0
                );

            end

            4: begin

                apb_read_check(
                    FIFO_STATUS,0,'1,0
                );

            end

            5: begin

                apb_read_check(
                    ERROR_STATUS,0,'1,0
                );

            end

            6: begin

                apb_write(ERROR_STATUS,value,0);

            end

            7: begin

                apb_read_check(TX_DATA,0,'1,1);

                expected_slave_errors++;

            end

            8: begin

                apb_read_check(RX_DATA,0,'1,1);

                expected_slave_errors++;

            end

            9: begin

                apb_write(RX_DATA,value,1);

                expected_slave_errors++;

            end

            10: begin

                apb_read_check(
                    invalid_addr,0,'1,1
                );

                expected_slave_errors++;

            end

            11: begin

                apb_write(invalid_addr,value,1);

                expected_slave_errors++;

            end

            default:

                $fatal(1,"INVALID RANDOM SCENARIO");

        endcase

        // Check that unrelated state has
        // not changed after the transaction.

        if (dut.control_reg !== control_model ||
            dut.error_status_reg !== 0 ||
            dut.tx_fifo_count !== 0 ||
            dut.rx_fifo_count !== 0 ||
            dut.tx_busy !== 0 ||
            dut.rx_busy !== 0 ||
            tx_serial !== 1)

            $fatal(1,"REGISTER SIDE EFFECT ERROR");

        register_cov.sample(scenario);

        register_seen[scenario] = 1'b1;

        register_checks++;

    endtask

    initial begin

        int unsigned random_word;

        int scenario;

        logic [31:0] configuration;

        logic [1:0] tx_mode;
        logic [1:0] rx_mode;

        logic tx_stops;
        logic rx_stops;

        $display("====================================");

        $display("APB UART RANDOMIZED REGRESSION");

        $display("RANDOM SEED: A9C37521");

        $display("====================================");

        repeat (5) @(negedge PCLK);

        PRESETn = 1;

        repeat (5) @(negedge PCLK);

        // Phase 1: Randomized register accesses.

        for (int i = 0; i < REGISTER_TESTS; i++) begin

            random_word = next_random();

            if (i < 12)

                scenario = i;

            else

                scenario = random_word % 12;

            random_word = next_random();

            test_register(scenario,random_word);

        end

        if (register_checks != REGISTER_TESTS ||
            register_seen !== 12'hFFF)

            $fatal(1,"REGISTER COVERAGE INCOMPLETE");

        if (register_cov.get_inst_coverage() < 99.999)

            $fatal(1,"REGISTER COVERGROUP INCOMPLETE");

        apb_read_check(
            CONTROL,
            {26'b0,control_model},
            '1,0
        );

        pass_case("2000 randomized register accesses");

        // Precompute serial stimulus.

        for (int i = 0; i < FRAME_TESTS; i++) begin

            random_word = next_random();

            tx_values[i] = random_word[7:0];

            random_word = next_random();

            rx_values[i] = random_word[7:0];

            if (i < 36) begin

                tx_formats[i] = i / 6;
                rx_formats[i] = i % 6;

            end else begin

                random_word = next_random();

                tx_formats[i] = random_word % 6;

                random_word = next_random();

                rx_formats[i] = random_word % 6;

            end

        end

        // Phase 2: Independent serial traffic.

        for (int i = 0; i < FRAME_TESTS; i++) begin

            tx_mode = 2'(tx_formats[i]/2);
            tx_stops = 1'(tx_formats[i]%2);

            rx_mode = 2'(rx_formats[i]/2);
            rx_stops = 1'(rx_formats[i]%2);

            configuration = 0;

            configuration[1:0] = tx_mode;
            configuration[2] = tx_stops;

            configuration[4:3] = rx_mode;
            configuration[5] = rx_stops;

            apb_write(CONTROL,configuration,0);

            apb_read_check(
                CONTROL,configuration,'1,0
            );

            fork

                apb_write(
                    TX_DATA,
                    {24'b0,tx_values[i]},
                    0
                );

                expect_tx(
                    tx_values[i],
                    tx_mode,
                    tx_stops
                );

                send_rx(
                    rx_values[i],
                    rx_mode,
                    rx_stops,
                    0,0
                );

            join

            wait (!dut.tx_busy);

            apb_read_check(
                RX_DATA,
                {24'b0,rx_values[i]},
                '1,0
            );

            rx_frames_verified++;

            apb_read_check(FIFO_STATUS,0,'1,0);

            apb_read_check(ERROR_STATUS,0,'1,0);

            format_cov.sample(
                tx_formats[i],
                rx_formats[i]
            );

            format_seen[
                tx_formats[i]*6+rx_formats[i]
            ] = 1'b1;

            format_checks++;

            if ((i+1)%16 == 0)

                $display(
                    "SERIAL SCENARIOS VERIFIED: %0d / %0d",
                    i+1,FRAME_TESTS
                );

        end

        pass_case("128 randomized full-duplex scenarios");

        repeat (5) @(negedge PCLK);

        if (tx_frames_verified != FRAME_TESTS ||
            rx_frames_verified != FRAME_TESTS ||
            tx_register_writes != FRAME_TESTS ||
            rx_register_reads != FRAME_TESTS ||
            tx_enqueue_count != FRAME_TESTS ||
            rx_dequeue_count != FRAME_TESTS)

            $fatal(1,"SERIAL ACCOUNTING FAILED");

        if (format_checks != FRAME_TESTS ||
            format_seen !== {36{1'b1}})

            $fatal(1,"FORMAT CROSS INCOMPLETE");

        if (format_cov.get_inst_coverage() < 99.999)

            $fatal(1,"FORMAT COVERGROUP INCOMPLETE");

        if (apb_errors != expected_slave_errors)

            $fatal(1,"SLAVE ERROR ACCOUNTING FAILED");

        // Serial transactions contain six APB
        // operations per verified frame pair.

        if (apb_reads + apb_writes !=
            REGISTER_TESTS + 1 + 6*FRAME_TESTS)

            $fatal(1,"TOTAL TRANSACTION COUNT FAILED");

        $display("====================================");

        $display("APB RANDOM FINAL SUMMARY");

        $display("Random register checks: %0d / 2000",
            register_checks);

        $display("Register scenario bins: %0d / 12",
            $countones(register_seen));

        $display("Register functional coverage: %0.2f%%",
            register_cov.get_inst_coverage());

        $display("TX verified frames: %0d",
            tx_frames_verified);

        $display("RX verified frames: %0d",
            rx_frames_verified);

        $display("Format cross bins: %0d / 36",
            $countones(format_seen));

        $display("Format functional coverage: %0.2f%%",
            format_cov.get_inst_coverage());

        $display("APB reads: %0d",apb_reads);

        $display("APB writes: %0d",apb_writes);

        $display("Total APB transactions: %0d",
            apb_reads+apb_writes);

        $display("Expected slave errors: %0d",
            expected_slave_errors);

        $display("Observed slave errors: %0d",
            apb_errors);

        $display("TX enqueue count: %0d",
            tx_enqueue_count);

        $display("RX dequeue count: %0d",
            rx_dequeue_count);

        $display("APB UART RANDOM TESTS: PASS");

        $display("====================================");

        $finish;

    end

    initial begin

        #50000000;

        $fatal(1,"RANDOM APB TIMEOUT");

    end

endmodule

