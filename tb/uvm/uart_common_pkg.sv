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



interface uart_wire_if(input logic clk);
    logic rx = 1;
    wire tx;
    wire irq;
endinterface

package uart_common_pkg;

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

    
class uart_frame extends uvm_sequence_item;

    `uvm_object_utils(uart_frame)

    rand bit [7:0] data;
    bit bad_parity;
    bit parity_enable = 1;

    function new(string name="uart_frame");
        super.new(name);
    endfunction

endclass

class uart_wire_sequencer extends
    uvm_sequencer #(uart_frame);

    `uvm_component_utils(uart_wire_sequencer)

    function new(string n,uvm_component p);
        super.new(n,p);
    endfunction

endclass

class uart_wire_driver extends
    uvm_driver #(uart_frame);

    `uvm_component_utils(uart_wire_driver)

    virtual uart_wire_if vif;

    function new(string n,uvm_component p);
        super.new(n,p);
    endfunction

    function void build_phase(uvm_phase phase);

        super.build_phase(phase);

        if (!uvm_config_db#(virtual uart_wire_if)::get(
            this,"","wire_vif",vif))
            `uvm_fatal("NOVIF","UART interface missing")

    endfunction

    task run_phase(uvm_phase phase);

        uart_frame f;

        forever begin

            seq_item_port.get_next_item(f);

            @(negedge vif.clk);

            vif.rx=0;
            #1000;

            for(int i=0;i<8;i++) begin
                vif.rx=f.data[i];
                #1000;
            end

            if(f.parity_enable) begin
                vif.rx=(^f.data)^f.bad_parity;
                #1000;
            end

            vif.rx=1;
            #3000;

            seq_item_port.item_done();

        end

    endtask

endclass

class uart_wire_monitor extends uvm_monitor;

    `uvm_component_utils(uart_wire_monitor)

    virtual uart_wire_if vif;

    uvm_analysis_port #(uart_frame) observed;

    function new(string n,uvm_component p);

        super.new(n,p);
        observed=new("observed",this);

    endfunction

    function void build_phase(uvm_phase phase);

        super.build_phase(phase);

        if (!uvm_config_db#(virtual uart_wire_if)::get(
            this,"","wire_vif",vif))
            `uvm_fatal("NOVIF","UART monitor interface missing")

    endfunction

    task run_phase(uvm_phase phase);

        uart_frame f;

        wait(vif.tx===1'b1);

        forever begin

            @(negedge vif.tx);

            f=uart_frame::type_id::create("observed_frame");

            #500;

            if(vif.tx!==1'b0)
                `uvm_fatal("START","Invalid TX start bit")

            for(int i=0;i<8;i++) begin

                #1000;

                if($isunknown(vif.tx))
                    `uvm_fatal("TX_X","Unknown TX data")

                f.data[i]=vif.tx;

            end

            #1000;

            if(vif.tx!==1'b1)
                `uvm_fatal("STOP","Invalid TX stop bit")

            observed.write(f);

        end

    endtask

endclass

class uart_wire_agent extends uvm_agent;

    `uvm_component_utils(uart_wire_agent)

    uart_wire_sequencer seqr;
    uart_wire_driver drv;
    uart_wire_monitor mon;

    function new(string n,uvm_component p);
        super.new(n,p);
    endfunction

    function void build_phase(uvm_phase phase);

        super.build_phase(phase);

        mon=uart_wire_monitor::type_id::create("mon",this);

        if(get_is_active()==UVM_ACTIVE) begin

            seqr=uart_wire_sequencer::type_id::create(
                "seqr",this);

            drv=uart_wire_driver::type_id::create(
                "drv",this);

        end

    endfunction

    function void connect_phase(uvm_phase phase);

        super.connect_phase(phase);

        if(get_is_active()==UVM_ACTIVE)
            drv.seq_item_port.connect(seqr.seq_item_export);

    endfunction

endclass

class uart_virtual_sequencer extends
    uvm_sequencer #(uvm_sequence_item);

    `uvm_component_utils(uart_virtual_sequencer)

    apb_sequencer apb;
    uart_wire_sequencer serial_seqr;

    function new(string n,uvm_component p);
        super.new(n,p);
    endfunction

endclass

class uart_single_frame_seq extends
    uvm_sequence #(uart_frame);

    `uvm_object_utils(uart_single_frame_seq)

    uart_frame frame;

    function new(string n="uart_single_frame_seq");
        super.new(n);
    endfunction

    task body();
        start_item(frame);
        finish_item(frame);
    endtask

endclass

endpackage

