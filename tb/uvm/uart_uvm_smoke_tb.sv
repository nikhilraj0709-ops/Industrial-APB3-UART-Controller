`timescale 1ns / 1ps

interface uart_apb_if(input logic PCLK);

    logic PRESETn = 0;

    logic PSEL = 0;
    logic PENABLE = 0;
    logic PWRITE = 0;

    logic [11:0] PADDR = 0;
    logic [31:0] PWDATA = 0;

    wire [31:0] PRDATA;

    wire PREADY;
    wire PSLVERR;

endinterface


package uart_uvm_pkg;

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

        virtual uart_apb_if vif;

        function new(string name, uvm_component parent);
            super.new(name,parent);
        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            if (!uvm_config_db#(virtual uart_apb_if)::get(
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

        virtual uart_apb_if vif;

        uvm_analysis_port #(apb_item) analysis_port;

        function new(string name, uvm_component parent);

            super.new(name,parent);

            analysis_port = new("analysis_port",this);

        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            if (!uvm_config_db#(virtual uart_apb_if)::get(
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

    class uart_scoreboard extends uvm_scoreboard;

        `uvm_component_utils(uart_scoreboard)

        uvm_analysis_imp #(apb_item,uart_scoreboard) imp;

        logic [31:0] model_control = 0;
        logic [31:0] model_irq_enable = 0;
        logic [31:0] model_baud = 115200;

        int checked = 0;
        int passed = 0;
        int failed = 0;

        function new(string name, uvm_component parent);

            super.new(name,parent);

            imp = new("imp",this);

        endfunction

        function void write(apb_item tr);

            logic [31:0] expected;

            bit expected_error;
            bit match_ok;

            expected = 0;
            expected_error = 0;

            checked++;

            if (tr.write) begin

                case (tr.addr)

                    12'h008:
                        model_control = tr.data & 32'h3F;

                    12'h018:
                        model_irq_enable = tr.data & 32'h7FF;

                    12'h028: begin

                        if (tr.data == 0 ||
                            tr.data > 6250000)
                            expected_error = 1;

                        else
                            model_baud = tr.data;

                    end

                    default:
                        expected_error = 1;

                endcase

            end else begin

                case (tr.addr)

                    12'h008:
                        expected = model_control;

                    12'h018:
                        expected = model_irq_enable;

                    12'h024:
                        expected = 32'h00010002;

                    12'h028,12'h02C:
                        expected = model_baud;

                    default:
                        expected_error = 1;

                endcase

            end

            match_ok = (tr.error === expected_error);

            if (!tr.write && !expected_error)

                match_ok = match_ok &&
                    (tr.read_data === expected);

            if (match_ok) begin

                passed++;

            end else begin

                failed++;

                `uvm_error("SCOREBOARD",
                    $sformatf(
                        "addr=%h write=%b expected=%h actual=%h expected_error=%b actual_error=%b",
                        tr.addr,tr.write,expected,
                        tr.read_data,expected_error,tr.error
                    )
                )

            end

        endfunction

        function void check_phase(uvm_phase phase);

            super.check_phase(phase);

            if (checked != 16 || failed != 0 ||
                passed != checked)

                `uvm_error("COUNT",
                    "Unexpected scoreboard result")

        endfunction

        function void report_phase(uvm_phase phase);

            super.report_phase(phase);

            $display("UVM APB transactions checked: %0d",
                     checked);

            $display("UVM scoreboard passed: %0d",
                     passed);

            $display("UVM scoreboard failed: %0d",
                     failed);

            if (checked == 16 && passed == 16 &&
                failed == 0)

                $display("UART UVM SMOKE: PASS");

        endfunction

    endclass


    // Reusable APB agent.

    class apb_agent extends uvm_agent;

        `uvm_component_utils(apb_agent)

        apb_sequencer seqr;
        apb_driver drv;
        apb_monitor mon;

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

        endfunction

        function void connect_phase(uvm_phase phase);

            super.connect_phase(phase);

            drv.seq_item_port.connect(
                seqr.seq_item_export
            );

        endfunction

    endclass


    // UART verification environment.

    class uart_env extends uvm_env;

        `uvm_component_utils(uart_env)

        apb_agent agent;

        uart_scoreboard sb;

        function new(string name, uvm_component parent);
            super.new(name,parent);
        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            agent = apb_agent::type_id::create(
                "agent",this
            );

            sb = uart_scoreboard::type_id::create(
                "sb",this
            );

        endfunction

        function void connect_phase(uvm_phase phase);

            super.connect_phase(phase);

            agent.mon.analysis_port.connect(sb.imp);

        endfunction

    endclass


    // Register-access smoke sequence.

    class uart_smoke_sequence
        extends uvm_sequence #(apb_item);

        `uvm_object_utils(uart_smoke_sequence)

        function new(string name = "uart_smoke_sequence");
            super.new(name);
        endfunction

        task access_reg(
            input bit wr,
            input bit [11:0] addr,
            input bit [31:0] data = 0
        );

            apb_item tr;

            tr = apb_item::type_id::create("tr");

            start_item(tr);

            tr.write = wr;
            tr.addr = addr;
            tr.data = data;

            finish_item(tr);

        endtask

        task body();

            access_reg(0,12'h024);
            access_reg(0,12'h008);
            access_reg(0,12'h018);
            access_reg(0,12'h02C);

            access_reg(1,12'h008,32'hFFFFFFFF);
            access_reg(0,12'h008);

            access_reg(1,12'h018,32'hFFFFFFFF);
            access_reg(0,12'h018);

            access_reg(1,12'h028,9600);
            access_reg(0,12'h02C);

            access_reg(1,12'h028,1000000);
            access_reg(0,12'h028);

            access_reg(1,12'h028,0);
            access_reg(0,12'h02C);

            access_reg(1,12'h02C,9600);
            access_reg(0,12'h034);

        endtask

    endclass


    // UVM smoke test.

    class uart_smoke_test extends uvm_test;

        `uvm_component_utils(uart_smoke_test)

        uart_env env;

        function new(string name, uvm_component parent);
            super.new(name,parent);
        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            env = uart_env::type_id::create(
                "env",this
            );

        endfunction

        task run_phase(uvm_phase phase);

            uart_smoke_sequence seq;

            phase.raise_objection(this);

            seq = uart_smoke_sequence::type_id::create("seq");

            // Allow DUT reset and RX idle synchronization.

            #200;

            seq.start(env.agent.seqr);

            #100;

            phase.drop_objection(this);

        endtask

    endclass

endpackage


module uart_uvm_smoke_tb;

    import uvm_pkg::*;
    import uart_uvm_pkg::*;

    logic clk = 0;

    always #5 clk = ~clk;

    uart_apb_if apb(clk);

    wire tx_serial;
    wire irq;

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

        .tx_serial(tx_serial),
        .rx_serial(1'b1),

        .irq(irq)

    );

    initial begin

        repeat (5) @(negedge clk);

        apb.PRESETn = 1;

    end

    initial begin

        uvm_config_db#(virtual uart_apb_if)::set(
            null,"*","vif",apb
        );

        run_test("uart_smoke_test");

    end

    initial begin

        #10000000;

        $fatal(1,"UVM WATCHDOG TIMEOUT");

    end

endmodule
