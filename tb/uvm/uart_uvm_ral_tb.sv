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


package uart_uvm_ral_pkg;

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

    
    // Generic register with one configurable field.

    class uart_register extends uvm_reg;

        uvm_reg_field field;

        function new(string name = "uart_register");
            super.new(name,32,UVM_NO_COVERAGE);
        endfunction

        function void build(
            int width,
            string access_policy,
            bit volatile_field,
            uvm_reg_data_t reset_value
        );

            field = uvm_reg_field::type_id::create(
                "field"
            );

            field.configure(
                this,
                width,
                0,
                access_policy,
                volatile_field,
                reset_value,
                1,
                0,
                1
            );

        endfunction

    endclass


    // Complete programmable UART register map.

    class uart_reg_block extends uvm_reg_block;

        `uvm_object_utils(uart_reg_block)

        uart_register tx_data;
        uart_register rx_data;
        uart_register control;
        uart_register status_reg;
        uart_register fifo_status;
        uart_register error_status;
        uart_register irq_enable;
        uart_register irq_status;
        uart_register irq_clear;
        uart_register version_reg;
        uart_register baud_config;
        uart_register baud_active;
        uart_register baud_status;

        function new(string name = "uart_reg_block");
            super.new(name,UVM_NO_COVERAGE);
        endfunction

        function uart_register make_reg(
            string name,
            int width,
            string policy,
            string map_policy,
            bit is_volatile,
            uvm_reg_data_t reset_value,
            uvm_reg_addr_t address
        );

            uart_register r;

            r = new(name);

            r.configure(this,null,"");

            r.build(
                width,
                policy,
                is_volatile,
                reset_value
            );

            default_map.add_reg(
                r,address,map_policy
            );

            return r;

        endfunction

        function void build();

            default_map = create_map(
                "apb_map",
                0,
                4,
                UVM_LITTLE_ENDIAN,
                1
            );

            tx_data = make_reg(
                "TX_DATA",8,"WO","WO",1,0,'h000
            );

            rx_data = make_reg(
                "RX_DATA",8,"RO","RO",1,0,'h004
            );

            control = make_reg(
                "CONTROL",6,"RW","RW",0,0,'h008
            );

            status_reg = make_reg(
                "STATUS",15,"RO","RO",1,'h1550,'h00C
            );

            fifo_status = make_reg(
                "FIFO_STATUS",32,"RO","RO",1,0,'h010
            );

            error_status = make_reg(
                "ERROR_STATUS",5,"W1C","RW",1,0,'h014
            );

            irq_enable = make_reg(
                "IRQ_ENABLE",11,"RW","RW",0,0,'h018
            );

            irq_status = make_reg(
                "IRQ_STATUS",11,"RO","RO",1,3,'h01C
            );

            irq_clear = make_reg(
                "IRQ_CLEAR",11,"WO","WO",1,0,'h020
            );

            version_reg = make_reg(
                "VERSION",32,"RO","RO",0,
                'h00010002,'h024
            );

            baud_config = make_reg(
                "BAUD_CONFIG",32,"RW","RW",0,
                115200,'h028
            );

            baud_active = make_reg(
                "BAUD_ACTIVE",32,"RO","RO",1,
                115200,'h02C
            );

            baud_status = make_reg(
                "BAUD_STATUS",1,"RO","RO",1,
                1,'h030
            );

            lock_model();

        endfunction

    endclass


    // UVM RAL to APB transaction adapter.

    class uart_reg_adapter extends uvm_reg_adapter;

        `uvm_object_utils(uart_reg_adapter)

        function new(string name = "uart_reg_adapter");

            super.new(name);

            supports_byte_enable = 0;
            provides_responses = 0;

        endfunction

        virtual function uvm_sequence_item reg2bus(
            const ref uvm_reg_bus_op rw
        );

            apb_item tr;

            tr = apb_item::type_id::create("ral_apb");

            tr.write = (rw.kind == UVM_WRITE);
            tr.addr = rw.addr[11:0];
            tr.data = rw.data[31:0];

            return tr;

        endfunction

        virtual function void bus2reg(
            uvm_sequence_item bus_item,
            ref uvm_reg_bus_op rw
        );

            apb_item tr;

            if (!$cast(tr,bus_item))
                `uvm_fatal("ADAPTER","Invalid APB item")

            rw.kind = tr.write ? UVM_WRITE : UVM_READ;

            rw.addr = tr.addr;

            rw.data = tr.write ?
                tr.data : tr.read_data;

            rw.status = (tr.error === 1'b0) ?
                UVM_IS_OK : UVM_NOT_OK;

        endfunction

    endclass


    // Predictor receives completed APB transfers
    // from the passive monitor.

    class uart_ral_env extends uvm_env;

        `uvm_component_utils(uart_ral_env)

        apb_agent agent;

        uart_reg_block model;

        uart_reg_adapter adapter;

        uvm_reg_predictor #(apb_item) predictor;

        function new(string name,uvm_component parent);
            super.new(name,parent);
        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            agent = apb_agent::type_id::create(
                "agent",this
            );

            model = uart_reg_block::type_id::create(
                "model"
            );

            model.build();
            model.reset();

            adapter = uart_reg_adapter::type_id::create(
                "adapter"
            );

            predictor = uvm_reg_predictor#(
                apb_item
            )::type_id::create(
                "predictor",this
            );

        endfunction

        function void connect_phase(uvm_phase phase);

            super.connect_phase(phase);

            model.default_map.set_sequencer(
                agent.seqr,adapter
            );

            model.default_map.set_auto_predict(0);

            predictor.map = model.default_map;

            predictor.adapter = adapter;

            agent.mon.analysis_port.connect(
                predictor.bus_in
            );

        endfunction

    endclass


    // Independent expected-value checks.

    class uart_ral_test extends uvm_test;

        `uvm_component_utils(uart_ral_test)

        uart_ral_env env;

        int checks = 0;

        function new(string name,uvm_component parent);
            super.new(name,parent);
        endfunction

        function void build_phase(uvm_phase phase);

            super.build_phase(phase);

            env = uart_ral_env::type_id::create(
                "env",this
            );

        endfunction

        task verify(
            input bit condition,
            input string description
        );

            if (!condition)
                `uvm_fatal("RAL_CHECK",description)

            checks++;

            $display("RAL PASS: %s",description);

        endtask

        task read_check(
            uart_register r,
            uvm_reg_data_t expected
        );

            uvm_status_e st;
            uvm_reg_data_t value;

            r.read(st,value,UVM_FRONTDOOR);

            verify(
                st == UVM_IS_OK &&
                value === expected,
                $sformatf(
                    "%s expected=%h actual=%h",
                    r.get_name(),expected,value
                )
            );

        endtask

        task write_check(
            uart_register r,
            uvm_reg_data_t value,
            uvm_reg_data_t expected
        );

            uvm_status_e st;

            r.write(st,value,UVM_FRONTDOOR);

            verify(
                st == UVM_IS_OK,
                {"WRITE ",r.get_name()}
            );

            verify(
                r.get_mirrored_value() === expected,
                {"MIRROR ",r.get_name()}
            );

            read_check(r,expected);

        endtask

        task run_phase(uvm_phase phase);

            uvm_status_e st;

            phase.raise_objection(this);

            #200;

            // Reset values.

            read_check(env.model.control,0);
            read_check(env.model.irq_enable,0);
            read_check(env.model.version_reg,'h10002);
            read_check(env.model.status_reg,'h1550);
            read_check(env.model.fifo_status,0);
            read_check(env.model.error_status,0);
            read_check(env.model.irq_status,3);
            read_check(env.model.baud_config,115200);
            read_check(env.model.baud_active,115200);
            read_check(env.model.baud_status,1);

            // Exhaustive CONTROL field.

            for (int i = 0; i < 64; i++) begin

                write_check(
                    env.model.control,
                    i,i
                );

            end

            // Interrupt-enable field.

            for (int i = 0; i < 11; i++) begin

                write_check(
                    env.model.irq_enable,
                    32'h1 << i,
                    32'h1 << i
                );

            end

            write_check(
                env.model.irq_enable,'h7FF,'h7FF
            );

            write_check(
                env.model.irq_enable,0,0
            );

            // Programmable baud and read-only alias.

            write_check(
                env.model.baud_config,9600,9600
            );

            read_check(env.model.baud_active,9600);

            write_check(
                env.model.baud_config,
                1000000,1000000
            );

            read_check(env.model.baud_active,1000000);

            // Invalid baud write must be rejected.

            env.model.baud_config.write(
                st,0,UVM_FRONTDOOR
            );

            verify(
                st == UVM_NOT_OK,
                "Zero baud rejected"
            );

            read_check(
                env.model.baud_config,1000000
            );

            read_check(
                env.model.baud_active,1000000
            );

            // W1C access while no error is pending.

            env.model.error_status.write(
                st,'h1F,UVM_FRONTDOOR
            );

            verify(
                st == UVM_IS_OK,
                "ERROR_STATUS W1C access"
            );

            read_check(env.model.error_status,0);

            env.model.irq_clear.write(
                st,'h7FF,UVM_FRONTDOOR
            );

            verify(
                st == UVM_IS_OK,
                "IRQ_CLEAR write-only access"
            );

            read_check(env.model.irq_status,3);

            $display("==============================");
            $display("RAL CHECKS: %0d",checks);
            $display("UART UVM RAL: PASS");
            $display("==============================");

            phase.drop_objection(this);

        endtask

    endclass

endpackage

module uart_uvm_ral_tb;

    import uvm_pkg::*;
    import uart_uvm_ral_pkg::*;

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

        run_test("uart_ral_test");

    end

    initial begin

        #10000000;

        $fatal(1,"UVM WATCHDOG TIMEOUT");

    end

endmodule

