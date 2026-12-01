`timescale 1ns / 1ps

interface uart_serial_apb_if(input logic PCLK);

    logic PRESETn = 0;
    logic rx_serial = 1;
    wire tx_serial;
    wire irq;

    logic PSEL = 0;
    logic PENABLE = 0;
    logic PWRITE = 0;

    logic [11:0] PADDR = 0;
    logic [31:0] PWDATA = 0;

    wire [31:0] PRDATA;

    wire PREADY;
    wire PSLVERR;

endinterface


package uart_uvm_tx_stress_pkg;

    import uvm_pkg::*;

    `include "uvm_macros.svh"

    // APB transaction object.

    class apb_item extends uvm_sequence_item;

        rand bit write;
        rand bit [11:0] addr;
        rand bit [31:0] data;

        logic [31:0] read_data;
        logic error;

        `uvm_object_utils(apb_item)

        function new(string name = "apb_item");
            super.new(name);
        endfunction

    endclass


    // APB sequencer.

    class apb_sequencer
        extends uvm_sequencer #(apb_item);

        `uvm_component_utils(apb_sequencer)

        function new(string name, uvm_component parent);
            super.new(name,parent);
        endfunction

    endclass


    // Active APB driver.

    class apb_driver extends uvm_driver #(apb_item);

        `uvm_component_utils(apb_driver)

        virtual uart_serial_apb_if vif;

        function new(string name, uvm_component parent);
            super.new(name,parent);
        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            if (!uvm_config_db#(virtual uart_serial_apb_if)::get(
                this,"","vif",vif
            ))
                `uvm_fatal("NOVIF","APB interface missing")

        endfunction

        task run_phase(uvm_phase phase);

            apb_item tr;
            int cycles;

            wait(vif.PRESETn === 1'b1);

            forever begin

                seq_item_port.get_next_item(tr);

                @(negedge vif.PCLK);

                vif.PSEL = 1;
                vif.PENABLE = 0;
                vif.PWRITE = tr.write;
                vif.PADDR = tr.addr;
                vif.PWDATA = tr.data;

                @(negedge vif.PCLK);

                vif.PENABLE = 1;

                cycles = 0;

                do begin

                    @(posedge vif.PCLK);

                    cycles++;

                    if (cycles > 1000000)
                        `uvm_fatal("TIMEOUT","APB timeout")

                end while (vif.PREADY !== 1'b1);

                tr.read_data = vif.PRDATA;
                tr.error = vif.PSLVERR;

                @(negedge vif.PCLK);

                vif.PSEL = 0;
                vif.PENABLE = 0;

                seq_item_port.item_done();

            end

        endtask

    endclass


    // Passive APB monitor.

    class apb_monitor extends uvm_monitor;

        `uvm_component_utils(apb_monitor)

        virtual uart_serial_apb_if vif;

        uvm_analysis_port #(apb_item) analysis_port;

        function new(string name, uvm_component parent);

            super.new(name,parent);

            analysis_port = new("analysis_port",this);

        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            if (!uvm_config_db#(virtual uart_serial_apb_if)::get(
                this,"","vif",vif
            ))
                `uvm_fatal("NOVIF","Monitor interface missing")

        endfunction

        task run_phase(uvm_phase phase);

            apb_item tr;

            forever begin

                @(posedge vif.PCLK);

                if (vif.PRESETn === 1'b1 &&
                    vif.PSEL === 1'b1 &&
                    vif.PENABLE === 1'b1 &&
                    vif.PREADY === 1'b1) begin

                    tr = apb_item::type_id::create("observed");

                    tr.write = vif.PWRITE;
                    tr.addr = vif.PADDR;
                    tr.data = vif.PWDATA;

                    tr.read_data = vif.PRDATA;
                    tr.error = vif.PSLVERR;

                    analysis_port.write(tr);

                end

            end

        endtask

    endclass


    // Independent register reference model.



    // ==========================================
    // Serial transaction
    // ==========================================

    class serial_item extends uvm_sequence_item;

        rand bit [7:0] tx_payload;
        rand bit [7:0] rx_payload;

        int unsigned baud;
        bit [1:0] parity_mode;
        bit two_stop;

        `uvm_object_utils(serial_item)

        function new(string name = "serial_item");
            super.new(name);
        endfunction

    endclass


    // ==========================================
    // Independent end-to-end scoreboard
    // ==========================================

    class serial_scoreboard extends uvm_scoreboard;

        `uvm_component_utils(serial_scoreboard)

        uvm_analysis_imp #(apb_item,serial_scoreboard) imp;

        bit [7:0] tx_expected[$];
        bit [7:0] rx_expected[$];

        int apb_checks = 0;
        int tx_checks = 0;
        int rx_checks = 0;
        int failed = 0;

        function new(string name, uvm_component parent);

            super.new(name,parent);

            imp = new("imp",this);

        endfunction

        function void expect_rx(bit [7:0] value);

            rx_expected.push_back(value);

        endfunction

        function void write(apb_item t);

            bit [7:0] expected;

            apb_checks++;

            if (t.error !== 1'b0) begin

                failed++;

                `uvm_error("APB","Unexpected APB error")

                return;

            end

            if (t.write && t.addr == 12'h000)

                tx_expected.push_back(t.data[7:0]);

            if (!t.write && t.addr == 12'h004) begin

                if (rx_expected.size() == 0) begin

                    failed++;

                    `uvm_error("RX","Unexpected RX data")

                    return;

                end

                expected = rx_expected.pop_front();

                if (t.read_data !== {24'b0,expected}) begin

                    failed++;

                    `uvm_error("RX",
                        $sformatf(
                            "Expected=%h Actual=%h",
                            expected,t.read_data
                        )
                    )

                end else

                    rx_checks++;

            end

        endfunction

        function void check_tx(logic [7:0] actual);

            bit [7:0] expected;

            if (tx_expected.size() == 0) begin

                failed++;

                `uvm_error("TX","Unexpected serial frame")

                return;

            end

            expected = tx_expected.pop_front();

            if (actual !== expected) begin

                failed++;

                `uvm_error("TX",
                    $sformatf(
                        "Expected=%h Actual=%h",
                        expected,actual
                    )
                )

            end else

                tx_checks++;

        endfunction

        function void check_phase(uvm_phase phase);

            super.check_phase(phase);

            if (tx_checks != 256 ||
                rx_checks != 0 ||
                failed != 0 ||
                tx_expected.size() != 0 ||
                rx_expected.size() != 0)

                `uvm_error("SCOREBOARD",
                    "Incomplete serial verification"
                )

        endfunction

        function void report_phase(uvm_phase phase);

            super.report_phase(phase);

            $display("UVM serial TX checks: %0d",tx_checks);

            $display("UVM serial RX checks: %0d",rx_checks);

            $display("UVM serial scoreboard failures: %0d",
                     failed);

            $display("UVM APB observations: %0d",apb_checks);

            if (tx_checks == 256 &&
                rx_checks == 0 &&
                failed == 0 &&
                tx_expected.size() == 0 &&
                rx_expected.size() == 0)

                $display("UART UVM TX STRESS SCOREBOARD: PASS");

        endfunction

    endclass


    // ==========================================
    // External UART RX stimulus driver
    // ==========================================

    class serial_rx_driver extends uvm_component;

        `uvm_component_utils(serial_rx_driver)

        virtual uart_serial_apb_if vif;

        function new(string name, uvm_component parent);

            super.new(name,parent);

        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            if (!uvm_config_db#(
                virtual uart_serial_apb_if
            )::get(this,"","vif",vif))

                `uvm_fatal("NOVIF","RX interface missing")

        endfunction

        task send_frame(serial_item tr);

            real period_ns;

            bit parity_value;

            period_ns = 1.0e9 / tr.baud;

            parity_value = ^tr.rx_payload;

            if (tr.parity_mode == 2)
                parity_value = ~parity_value;

            @(negedge vif.PCLK);

            vif.rx_serial = 0;

            #(period_ns);

            for (int i=0; i<8; i++) begin

                vif.rx_serial = tr.rx_payload[i];

                #(period_ns);

            end

            if (tr.parity_mode != 0) begin

                vif.rx_serial = parity_value;

                #(period_ns);

            end

            vif.rx_serial = 1;

            #(period_ns);

            if (tr.two_stop)
                #(period_ns);

        endtask

    endclass


    // ==========================================
    // Independent UART TX serial monitor
    // ==========================================

    class serial_tx_monitor extends uvm_monitor;

        `uvm_component_utils(serial_tx_monitor)

        virtual uart_serial_apb_if vif;

        serial_scoreboard sb;

        function new(string name, uvm_component parent);

            super.new(name,parent);

        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            if (!uvm_config_db#(
                virtual uart_serial_apb_if
            )::get(this,"","vif",vif))

                `uvm_fatal("NOVIF","TX interface missing")

        endfunction

        task receive_frame(serial_item tr);

            real period_ns;

            logic [7:0] actual;

            logic parity_value;

            period_ns = 1.0e9 / tr.baud;

            @(negedge vif.tx_serial);

            #(period_ns/2.0);

            if (vif.tx_serial !== 0)
                `uvm_error("START","Invalid start bit")

            for (int i=0; i<8; i++) begin

                #(period_ns);

                actual[i] = vif.tx_serial;

            end

            parity_value = ^actual;

            if (tr.parity_mode == 2)
                parity_value = ~parity_value;

            if (tr.parity_mode != 0) begin

                #(period_ns);

                if (vif.tx_serial !== parity_value)

                    `uvm_error("PARITY","TX parity mismatch")

            end

            #(period_ns);

            if (vif.tx_serial !== 1)
                `uvm_error("STOP","Invalid first stop bit")

            if (tr.two_stop) begin

                #(period_ns);

                if (vif.tx_serial !== 1)

                    `uvm_error("STOP","Invalid second stop bit")

            end

            sb.check_tx(actual);

        endtask

    endclass


    // ==========================================
    // Functional coverage
    // ==========================================

    class serial_coverage extends uvm_component;

        `uvm_component_utils(serial_coverage)

        bit [17:0] seen = 0;

        covergroup format_cg with function sample(
            int unsigned baud,
            bit [1:0] parity_mode,
            bit two_stop
        );

            option.per_instance = 1;

            baud_cp: coverpoint baud {

                bins rates[] = {
                    57600,230400,1000000
                };

            }

            parity_cp: coverpoint parity_mode {

                bins modes[] = {0,1,2};

            }

            stop_cp: coverpoint two_stop {

                bins stops[] = {0,1};

            }

            format_cross:
                cross baud_cp,parity_cp,stop_cp;

        endgroup

        function new(string name, uvm_component parent);

            super.new(name,parent);

            format_cg = new();

        endfunction

        function void sample_frame(serial_item tr);

            int rate_index;
            int index;

            case (tr.baud)

                57600: rate_index = 0;

                230400: rate_index = 1;

                1000000: rate_index = 2;

                default: begin

                    `uvm_error("COV","Unexpected baud")

                    return;

                end

            endcase

            index = rate_index*6 +
                    int'(tr.parity_mode)*2 +
                    int'(tr.two_stop);

            seen[index] = 1;

            format_cg.sample(
                tr.baud,tr.parity_mode,tr.two_stop
            );

        endfunction

        function void check_phase(uvm_phase phase);

            super.check_phase(phase);

            if (seen !== 18'h3FFFF)

                `uvm_error("COVERAGE",
                    "Missing serial format combinations"
                )

        endfunction

        function void report_phase(uvm_phase phase);

            super.report_phase(phase);

            $display("Serial format bins: %0d / 18",
                     $countones(seen));

            $display("Serial functional coverage: %0.2f%%",
                     format_cg.get_inst_coverage());

        endfunction

    endclass


    // ==========================================
    // Integrated UVM environment
    // ==========================================

    class uart_serial_env extends uvm_env;

        `uvm_component_utils(uart_serial_env)

        apb_sequencer seqr;
        apb_driver drv;
        apb_monitor mon;

        serial_rx_driver rx_drv;
        serial_tx_monitor tx_mon;

        serial_scoreboard sb;
        serial_coverage cov;

        function new(string name, uvm_component parent);

            super.new(name,parent);

        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            seqr = apb_sequencer::type_id::create(
                "seqr",this
            );

            drv = apb_driver::type_id::create(
                "drv",this
            );

            mon = apb_monitor::type_id::create(
                "mon",this
            );

            rx_drv = serial_rx_driver::type_id::create(
                "rx_drv",this
            );

            tx_mon = serial_tx_monitor::type_id::create(
                "tx_mon",this
            );

            sb = serial_scoreboard::type_id::create(
                "sb",this
            );

            

        endfunction

        function void connect_phase(uvm_phase phase);

            super.connect_phase(phase);

            drv.seq_item_port.connect(
                seqr.seq_item_export
            );

            mon.analysis_port.connect(sb.imp);

            tx_mon.sb = sb;

        endfunction

    endclass


    // ==========================================
    // APB and serial coordinated sequence
    // ==========================================

    class uart_tx_stress_sequence
        extends uvm_sequence #(apb_item);

        `uvm_object_utils(uart_tx_stress_sequence)

        uart_serial_env env;

        function new(
            string name = "uart_tx_stress_sequence"
        );

            super.new(name);

        endfunction

        task access_reg(
            input bit wr,
            input bit [11:0] addr,
            input bit [31:0] data,
            output logic [31:0] result
        );

            apb_item t;

            t = apb_item::type_id::create("reg_access");

            start_item(t);

            t.write = wr;
            t.addr = addr;
            t.data = data;

            finish_item(t);

            result = t.read_data;

            if (t.error !== 0)

                `uvm_fatal("APB","Register access failed")

        endtask

        task write_reg(
            input bit [11:0] addr,
            input bit [31:0] value
        );

            logic [31:0] unused;

            access_reg(1,addr,value,unused);

        endtask

        task read_check(
            input bit [11:0] addr,
            input bit [31:0] expected,
            input bit [31:0] mask = 32'hFFFFFFFF
        );

            logic [31:0] value;

            access_reg(0,addr,0,value);

            if ((value & mask) !== (expected & mask))

                `uvm_error("REGCHECK",
                    $sformatf(
                        "Addr=%h expected=%h actual=%h",
                        addr,expected,value
                    )
                )

        endtask

        task wait_idle();

            logic [31:0] value;

            int retries;

            retries = 0;

            do begin

                access_reg(0,12'h030,0,value);

                retries++;

                if (retries > 100000)

                    `uvm_fatal("IDLE","UART idle timeout")

            end while (value[0] !== 1'b1);

        endtask

        task test_frame(serial_item tr);

            logic [31:0] control_value;
            logic [31:0] unused;

            wait_idle();

            write_reg(12'h028,tr.baud);

            read_check(12'h02C,tr.baud);

            control_value = 0;

            control_value[1:0] = tr.parity_mode;
            control_value[2] = tr.two_stop;

            control_value[4:3] = tr.parity_mode;
            control_value[5] = tr.two_stop;

            write_reg(12'h008,control_value);

            read_check(12'h008,control_value);

            write_reg(12'h020,32'h7FF);

            env.sb.expect_rx(tr.rx_payload);

            // Concurrent full-duplex traffic.

            fork

                begin

                    env.tx_mon.receive_frame(tr);

                end

                begin

                    write_reg(
                        12'h000,
                        {24'b0,tr.tx_payload}
                    );

                end

                begin

                    env.rx_drv.send_frame(tr);

                end

            join

            // Allow RX FIFO completion.

            #300;

            wait_idle();

            access_reg(0,12'h004,0,unused);

            read_check(12'h014,0);

            read_check(12'h01C,4,4);

            if (env.drv.vif.irq !== 1'b1)

                `uvm_error("IRQ","TX completion IRQ missing")

            write_reg(12'h020,4);

            if (env.drv.vif.irq !== 1'b0)

                `uvm_error("IRQ","IRQ clear failure")

            env.cov.sample_frame(tr);

        endtask

        
        int burst_checks = 0;
        int payload_count = 0;

        bit [255:0] payload_seen = 0;

        localparam int TEST_BAUD = 1000000;

        task verify_burst(
            input int unsigned rate
        );

            serial_item format_item;

            serial_item random_item;

            logic [31:0] fifo_value;

            bit [7:0] payload;

            format_item =
                serial_item::type_id::create(
                    "format_item"
                );

            format_item.baud = rate;

            format_item.parity_mode = 0;

            format_item.two_stop = 0;

            wait_idle();

            write_reg(12'h028,rate);

            read_check(12'h02C,rate);

            write_reg(12'h008,0);

            write_reg(12'h020,32'h7FF);

            fork

                begin : tx_decode

                    // Decode every physical serial frame.
                    // Expected data comes independently
                    // from the APB monitor scoreboard.

                    for (int i=0; i<128; i++) begin

                        env.tx_mon.receive_frame(
                            format_item
                        );

                    end

                end

                begin : tx_producer

                    // Keep producing traffic until the
                    // TX FIFO reaches saturation.

                    for (int i=0; i<128; i++) begin

                        random_item =
                            serial_item::type_id::create(
                                "burst_payload"
                            );

                        if (!random_item.randomize())

                            `uvm_fatal(
                                "RAND",
                                "Payload randomization failed"
                            )

                        payload =
                            random_item.tx_payload;

                        payload_seen[payload] = 1;

                        write_reg(
                            12'h000,
                            {24'b0,payload}
                        );

                        payload_count++;

                    end

                end

            join

            wait_idle();

            // Both TX and RX FIFOs must be empty.

            read_check(12'h010,0);

            read_check(12'h014,0);

            read_check(12'h01C,4,4);

            if (env.drv.vif.irq !== 1'b1)

                `uvm_fatal(
                    "IRQ",
                    "TX completion interrupt missing"
                )

            write_reg(12'h020,4);

            if (env.drv.vif.irq !== 1'b0)

                `uvm_fatal(
                    "IRQ",
                    "TX interrupt clear failed"
                )

            burst_checks++;

            $display(
                "TX BURST PASS: baud=%0d frames=128",
                rate
            );

        endtask


        task body();

            read_check(
                12'h024,
                32'h00010002
            );

            write_reg(12'h018,4);

            verify_burst(230400);

            verify_burst(TEST_BAUD);

            if (burst_checks != 2 ||
                payload_count != 256)

                `uvm_fatal(
                    "SUMMARY",
                    "TX stress count mismatch"
                )

            $display(
                "TX burst checks: %0d / 2",
                burst_checks
            );

            $display(
                "Random payloads transmitted: %0d",
                payload_count
            );

            $display(
                "Unique TX payload values: %0d / 256",
                $countones(payload_seen)
            );

            $display(
                "TX BURST SEQUENCE: PASS"
            );

        endtask


    endclass


    // ==========================================
    // UVM serial test
    // ==========================================

    class uart_tx_stress_test extends uvm_test;

        `uvm_component_utils(uart_tx_stress_test)

        uart_serial_env env;

        function new(string name, uvm_component parent);

            super.new(name,parent);

        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            env = uart_serial_env::type_id::create(
                "env",this
            );

        endfunction

        task run_phase(uvm_phase phase);

            uart_tx_stress_sequence seq;

            phase.raise_objection(this);

            seq = uart_tx_stress_sequence::type_id::create(
                "seq"
            );

            seq.env = env;

            #200;

            seq.start(env.seqr);

            #100;

            phase.drop_objection(this);

        endtask

    endclass

endpackage


// ==========================================
// Top-level DUT integration
// ==========================================

module uart_uvm_tx_stress_tb;

    import uvm_pkg::*;
    import uart_uvm_tx_stress_pkg::*;

    logic clk = 0;

    always #5 clk = ~clk;

    uart_serial_apb_if apb(clk);

    uart_apb_irq_prog dut (

        .PCLK(clk),
        .PRESETn(apb.PRESETn),

        .PSEL(apb.PSEL),
        .PENABLE(apb.PENABLE),
        .PWRITE(apb.PWRITE),

        .PADDR(apb.PADDR),
        .PWDATA(apb.PWDATA),

        .PRDATA(apb.PRDATA),
        .PREADY(apb.PREADY),
        .PSLVERR(apb.PSLVERR),

        .tx_serial(apb.tx_serial),
        .rx_serial(apb.rx_serial),
        .irq(apb.irq)

    );

    initial begin

        repeat (5) @(negedge clk);

        apb.PRESETn = 1;

    end

    initial begin

        uvm_config_db#(
            virtual uart_serial_apb_if
        )::set(null,"*","vif",apb);

        run_test("uart_tx_stress_test");

    end

    initial begin

        #50000000;

        $fatal(1,"SERIAL UVM WATCHDOG TIMEOUT");

    end



    int wait_cycles = 0;
    int completed_writes = 0;
    int completed_reads = 0;
    int protocol_failures = 0;

    bit stalled_transfer = 0;

    int stalled_transactions = 0;

    bit [11:0] held_addr;
    bit held_write;
    bit [31:0] held_data;

    covergroup stress_cg with function sample(
        bit waiting,
        bit writing
    );

        option.per_instance = 1;

        wait_cp: coverpoint waiting {
            bins no_wait = {0};
            bins with_wait = {1};
        }

        operation_cp: coverpoint writing {
            bins read_op = {0};
            bins write_op = {1};
        }

    endgroup

    stress_cg protocol_cov = new();

    // A01: Access requires slave selection.

    A01_ACCESS_SELECT:
        assert property (
            @(posedge clk)
            disable iff (!apb.PRESETn)
            apb.PENABLE |-> apb.PSEL
        )
        else begin
            protocol_failures++;
            $error("A01: ACCESS WITHOUT SELECT");
        end

    // A02: Setup must transition to access.

    A02_SETUP_ACCESS:
        assert property (
            @(posedge clk)
            disable iff (!apb.PRESETn)
            (apb.PSEL && !apb.PENABLE)
            |=>
            (apb.PSEL && apb.PENABLE)
        )
        else begin
            protocol_failures++;
            $error("A02: SETUP TO ACCESS FAILURE");
        end

    // A03: Request remains stable during wait.

    A03_WAIT_STABILITY:
        assert property (
            @(posedge clk)
            disable iff (!apb.PRESETn)
            (apb.PSEL && apb.PENABLE &&
             !apb.PREADY)
            |=>
            (apb.PSEL && apb.PENABLE &&
             $stable(apb.PADDR) &&
             $stable(apb.PWRITE) &&
             $stable(apb.PWDATA))
        )
        else begin
            protocol_failures++;
            $error("A03: APB WAIT STABILITY FAILURE");
        end

    // A04: Completed transfer must leave access.

    A04_TRANSFER_COMPLETION:
        assert property (
            @(posedge clk)
            disable iff (!apb.PRESETn)
            (apb.PSEL && apb.PENABLE &&
             apb.PREADY)
            |=>
            !apb.PENABLE
        )
        else begin
            protocol_failures++;
            $error("A04: INVALID NEXT ACCESS PHASE");
        end

    // A05: Slave error only on completed access.

    A05_SLAVE_ERROR:
        assert property (
            @(posedge clk)
            disable iff (!apb.PRESETn)
            apb.PSLVERR
            |->
            (apb.PSEL && apb.PENABLE &&
             apb.PREADY)
        )
        else begin
            protocol_failures++;
            $error("A05: INVALID SLAVE ERROR");
        end

    // A06: Response signals cannot be unknown.

    A06_RESPONSE_KNOWN:
        assert property (
            @(posedge clk)
            disable iff (!apb.PRESETn)
            (apb.PSEL && apb.PENABLE)
            |->
            (!$isunknown(apb.PREADY) &&
             !$isunknown(apb.PSLVERR))
        )
        else begin
            protocol_failures++;
            $error("A06: UNKNOWN APB RESPONSE");
        end

    // Independent procedural monitor.
    // Does not rely exclusively on simulator SVA.

    always @(posedge clk) begin

        if (!apb.PRESETn) begin

            stalled_transfer = 0;

        end else begin

            if (stalled_transfer) begin

                if (apb.PSEL !== 1 ||
                    apb.PENABLE !== 1 ||
                    apb.PADDR !== held_addr ||
                    apb.PWRITE !== held_write ||
                    apb.PWDATA !== held_data) begin

                    protocol_failures++;

                    $error(
                        "INDEPENDENT APB STABILITY FAILURE"
                    );

                end

            end

            if (apb.PSEL && apb.PENABLE) begin

                if (!apb.PREADY) begin

                    wait_cycles++;

                    if (!stalled_transfer) begin

                        stalled_transactions++;

                        held_addr = apb.PADDR;

                        held_write = apb.PWRITE;

                        held_data = apb.PWDATA;

                    end

                    stalled_transfer = 1;

                end else begin

                    protocol_cov.sample(
                        stalled_transfer,
                        apb.PWRITE
                    );

                    stalled_transfer = 0;

                    if (apb.PWRITE)
                        completed_writes++;

                    else
                        completed_reads++;

                end

            end

        end

    end

    final begin

        $display(
            "APB wait cycles: %0d",
            wait_cycles
        );

        $display(
            "APB stalled transactions: %0d",
            stalled_transactions
        );

        $display(
            "APB completed writes: %0d",
            completed_writes
        );

        $display(
            "APB completed reads: %0d",
            completed_reads
        );

        $display(
            "APB protocol failures: %0d",
            protocol_failures
        );

        $display(
            "TX stress functional coverage: %0.2f%%",
            protocol_cov.get_inst_coverage()
        );

        if (wait_cycles > 0 &&
            stalled_transactions > 0 &&
            protocol_failures == 0 &&
            completed_writes >= 256 &&
            completed_reads > 0)

            $display(
                "APB BACKPRESSURE AUDIT: PASS"
            );

        else

            $display(
                "APB BACKPRESSURE AUDIT: FAIL"
            );

    end

endmodule

