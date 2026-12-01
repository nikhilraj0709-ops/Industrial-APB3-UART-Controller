`timescale 1ns / 1ps

interface uart_reset_apb_if(input logic PCLK);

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


package uart_uvm_reset_pkg;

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

        virtual uart_reset_apb_if vif;

        function new(string name, uvm_component parent);
            super.new(name,parent);
        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            if (!uvm_config_db#(virtual uart_reset_apb_if)::get(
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

                end while (vif.PREADY !== 1'b1 && vif.PRESETn === 1'b1);

                tr.read_data = vif.PRDATA;
                tr.error = (!vif.PRESETn) ? 1'b1 : vif.PSLVERR;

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

        virtual uart_reset_apb_if vif;

        uvm_analysis_port #(apb_item) analysis_port;

        function new(string name, uvm_component parent);

            super.new(name,parent);

            analysis_port = new("analysis_port",this);

        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            if (!uvm_config_db#(virtual uart_reset_apb_if)::get(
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
                    tr.error = (!vif.PRESETn) ? 1'b1 : vif.PSLVERR;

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

            if (tx_checks != 3 ||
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

            if (tx_checks == 3 &&
                rx_checks == 0 &&
                failed == 0 &&
                tx_expected.size() == 0 &&
                rx_expected.size() == 0)

                $display("UART UVM RESET SCOREBOARD: PASS");

        endfunction

    endclass


    // ==========================================
    // External UART RX stimulus driver
    // ==========================================

    class serial_rx_driver extends uvm_component;

        `uvm_component_utils(serial_rx_driver)

        virtual uart_reset_apb_if vif;

        function new(string name, uvm_component parent);

            super.new(name,parent);

        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            if (!uvm_config_db#(
                virtual uart_reset_apb_if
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

        virtual uart_reset_apb_if vif;

        serial_scoreboard sb;

        function new(string name, uvm_component parent);

            super.new(name,parent);

        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            if (!uvm_config_db#(
                virtual uart_reset_apb_if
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

    class uart_reset_sequence
        extends uvm_sequence #(apb_item);

        `uvm_object_utils(uart_reset_sequence)

        covergroup checked_scenario_cg with function sample(int scenario);
            option.per_instance = 1;
            option.goal = 100;
            scenario_cp: coverpoint scenario {
                bins active_tx_reset = {0};
                bins queued_tx_reset = {1};
                bins stalled_apb_reset = {2};
                illegal_bins unexpected = default;
            }
        endgroup
        bit [2:0] checked_scenarios;


        uart_serial_env env;

        function new(
            string name = "uart_reset_sequence"
        );

            super.new(name);
            checked_scenario_cg = new();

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

        
        int reset_scenarios = 0;
        int recovery_checks = 0;
        int flushed_frames = 0;
        int aborted_transfers = 0;

        task configure_uart();

            wait_idle();

            write_reg(12'h028,1000000);

            read_check(12'h02C,1000000);

            write_reg(12'h008,0);

            write_reg(12'h018,4);

            write_reg(12'h020,32'h7FF);

        endtask


        // Wait for physical TX start.

        task wait_tx_start();

            int cycles;

            cycles = 0;

            while (env.drv.vif.tx_serial !== 0) begin

                @(negedge env.drv.vif.PCLK);

                cycles++;

                if (cycles > 100000)

                    `uvm_fatal(
                        "TXSTART",
                        "TX failed to start"
                    )

            end

        endtask


        // Reset DUT and discard pre-reset expected data.

        task reset_dut();

            @(negedge env.drv.vif.PCLK);

            env.drv.vif.PRESETn = 0;

            env.drv.vif.rx_serial = 1;

            flushed_frames += env.sb.tx_expected.size();

            env.sb.tx_expected.delete();

            env.sb.rx_expected.delete();

            repeat (5)
                @(negedge env.drv.vif.PCLK);

            if (env.drv.vif.tx_serial !== 1)

                `uvm_fatal(
                    "RESET",
                    "TX line not idle during reset"
                )

            if (env.drv.vif.irq !== 0)

                `uvm_fatal(
                    "RESET",
                    "IRQ active during reset"
                )

            env.drv.vif.PRESETn = 1;

            repeat (10)
                @(negedge env.drv.vif.PCLK);

        endtask


        // Validate architectural reset values.

        task check_reset_registers();

            read_check(12'h008,0);

            read_check(12'h010,0);

            read_check(12'h014,0);

            read_check(12'h018,0);

            read_check(12'h01C,0,32'h7C4);

            read_check(12'h02C,115200);

            read_check(12'h030,1,1);

            // No pre-reset queued TX data may reappear.

            repeat (2500) begin

                @(negedge env.drv.vif.PCLK);

                if (env.drv.vif.tx_serial !== 1)

                    `uvm_fatal(
                        "RESET",
                        "Unexpected stale TX frame"
                    )

            end

        endtask


        // Verify transmission after reset.

        task recovery_tx(input bit [7:0] payload);

            serial_item tr;

            configure_uart();

            tr = serial_item::type_id::create(
                "recovery_item"
            );

            tr.baud = 1000000;

            tr.parity_mode = 0;

            tr.two_stop = 0;

            tr.tx_payload = payload;

            fork

                begin

                    env.tx_mon.receive_frame(tr);

                end

                begin

                    write_reg(
                        12'h000,
                        {24'b0,payload}
                    );

                end

            join

            wait_idle();

            read_check(12'h010,0);

            read_check(12'h014,0);

            read_check(12'h01C,4,4);

            if (env.drv.vif.irq !== 1)

                `uvm_fatal(
                    "RECOVERY",
                    "TX interrupt missing"
                )

            write_reg(12'h020,4);

            if (env.drv.vif.irq !== 0)

                `uvm_fatal(
                    "RECOVERY",
                    "IRQ clear failed"
                )

            recovery_checks++;

            $display(
                "POST RESET TX RECOVERY: PASS data=%h",
                payload
            );

        endtask


        // TEST 1: Reset during active serial TX.

        task active_tx_reset();

            configure_uart();

            write_reg(12'h000,32'h55);

            wait_tx_start();

            #3000;

            read_check(12'h030,0,1);

            reset_dut();

            check_reset_registers();

            recovery_tx(8'hA5);

            reset_scenarios++;

            $display("ACTIVE TX RESET: PASS");

        endtask


        // TEST 2: Reset with queued TX frames.

        task queued_tx_reset();

            logic [31:0] fifo_count;

            configure_uart();

            for (int i=0; i<8; i++)

                write_reg(
                    12'h000,
                    32'(i+64)
                );

            access_reg(
                0,12'h010,0,fifo_count
            );

            if (fifo_count[15:0] == 0)

                `uvm_fatal(
                    "FIFO",
                    "Queued TX data not established"
                )

            wait_tx_start();

            reset_dut();

            check_reset_registers();

            recovery_tx(8'h3C);

            reset_scenarios++;

            $display("QUEUED TX RESET AND FLUSH: PASS");

        endtask


        // TEST 3: Reset during APB backpressure.

        task stalled_apb_reset();

            apb_item t;

            int stall_cycles;

            configure_uart();

            // Fill the TX FIFO and active serializer.

            for (int i=0; i<17; i++)

                write_reg(
                    12'h000,
                    32'(i+96)
                );

            fork

                begin

                    t = apb_item::type_id::create(
                        "aborted_write"
                    );

                    start_item(t);

                    t.write = 1;

                    t.addr = 12'h000;

                    t.data = 32'hEE;

                    finish_item(t);

                    if (t.error !== 1'b1)

                        `uvm_fatal(
                            "ABORT",
                            "Reset did not abort APB request"
                        )

                    aborted_transfers++;

                end

                begin

                    stall_cycles = 0;

                    while (!(env.drv.vif.PSEL &&
                             env.drv.vif.PENABLE &&
                             !env.drv.vif.PREADY)) begin

                        @(negedge env.drv.vif.PCLK);

                        stall_cycles++;

                        if (stall_cycles > 100000)

                            `uvm_fatal(
                                "STALL",
                                "APB backpressure not observed"
                            )

                    end

                    // Assert reset only after observing
                    // an actual stalled transaction.

                    reset_dut();

                end

            join

            check_reset_registers();

            recovery_tx(8'hC7);

            reset_scenarios++;

            $display("STALLED APB RESET: PASS");

        endtask


        task body();

            read_check(
                12'h024,
                32'h00010002
            );

            active_tx_reset();
            checked_scenarios[0] = 1;
            checked_scenario_cg.sample(0);

            queued_tx_reset();
            checked_scenarios[1] = 1;
            checked_scenario_cg.sample(1);

            stalled_apb_reset();
            checked_scenarios[2] = 1;
            checked_scenario_cg.sample(2);

            if (reset_scenarios != 3 ||
                recovery_checks != 3 ||
                aborted_transfers != 1 ||
                flushed_frames != 26)

                `uvm_fatal(
                    "SUMMARY",
                    "Reset regression count mismatch"
                )

            $display("====================================");

            $display(
                "Reset scenarios: %0d / 3",
                reset_scenarios
            );

            $display(
                "Post-reset TX recovery: %0d / 3",
                recovery_checks
            );

            $display(
                "Pre-reset discarded frames: %0d",
                flushed_frames
            );

            $display(
                "Aborted APB transactions: %0d",
                aborted_transfers
            );

            if (checked_scenarios !== 3'b111 || checked_scenario_cg.get_inst_coverage() < 100.0)
                `uvm_fatal("COVERAGE", "Checked scenario coverage incomplete")
            $display("PATCH_FUNCTIONAL reset BINS=%0d/3 COVERAGE=%0.2f", $countones(checked_scenarios), checked_scenario_cg.get_inst_coverage());
            $display("ADVANCED UVM RESET: PASS");

            $display("====================================");

        endtask


    endclass


    // ==========================================
    // UVM serial test
    // ==========================================

    class uart_reset_test extends uvm_test;

        `uvm_component_utils(uart_reset_test)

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

            uart_reset_sequence seq;

            phase.raise_objection(this);

            seq = uart_reset_sequence::type_id::create(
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

module uart_uvm_reset_tb;

    import uvm_pkg::*;
    import uart_uvm_reset_pkg::*;

    logic clk = 0;

    always #5 clk = ~clk;

    uart_reset_apb_if apb(clk);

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
            virtual uart_reset_apb_if
        )::set(null,"*","vif",apb);

        run_test("uart_reset_test");

    end

    initial begin

        #50000000;

        $fatal(1,"SERIAL UVM WATCHDOG TIMEOUT");

    end

endmodule

