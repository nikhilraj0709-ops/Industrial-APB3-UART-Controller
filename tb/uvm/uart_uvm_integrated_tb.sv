
`timescale 1ns/1ps

package uart_integrated_pkg;

import uvm_pkg::*;
import uart_common_pkg::*;

`include "uvm_macros.svh"

class uart_integrated_env extends uart_ral_env;

    `uvm_component_utils(uart_integrated_env)

    uart_wire_agent serial_agent;
    uart_virtual_sequencer vs;
    uvm_tlm_analysis_fifo #(uart_frame) tx_fifo;

    function new(string n,uvm_component p);
        super.new(n,p);
    endfunction

    function void build_phase(uvm_phase phase);

        super.build_phase(phase);

        serial_agent=uart_wire_agent::type_id::create(
            "serial_agent",this);

        vs=uart_virtual_sequencer::type_id::create(
            "vs",this);

        tx_fifo=new("tx_fifo",this);

    endfunction

    function void connect_phase(uvm_phase phase);

        super.connect_phase(phase);

        vs.apb=agent.seqr;
        vs.serial_seqr=serial_agent.seqr;

        serial_agent.mon.observed.connect(
            tx_fifo.analysis_export);

    endfunction

endclass

class uart_integration_sequence extends
    uvm_sequence #(uvm_sequence_item);

    `uvm_object_utils(uart_integration_sequence)

    uart_integrated_env env;
    virtual uart_wire_if vif;

    int checks=0;

    function new(string n="uart_integration_sequence");
        super.new(n);
    endfunction

    task check(bit ok,string msg);

        if(!ok)
            `uvm_fatal("CHECK",msg)

        checks++;

        $display("INTEGRATED PASS: %s",msg);

    endtask

    task wr(uart_register r,uvm_reg_data_t d);

        uvm_status_e st;

        r.write(st,d,UVM_FRONTDOOR);

        check(st==UVM_IS_OK,{"WRITE ",r.get_name()});

    endtask

    task rd(uart_register r,uvm_reg_data_t expected);

        uvm_status_e st;
        uvm_reg_data_t d;

        r.read(st,d,UVM_FRONTDOOR);

        check(
            st==UVM_IS_OK && d===expected,
            $sformatf("%s expected=%h actual=%h",
                r.get_name(),expected,d)
        );

    endtask

    task send_rx(bit[7:0] data,bit bad);

        uart_single_frame_seq seq;

        seq=uart_single_frame_seq::type_id::create(
            "rx_seq");

        seq.frame=uart_frame::type_id::create(
            "rx_frame");

        seq.frame.data=data;
        seq.frame.bad_parity=bad;

        seq.start(env.vs.serial_seqr);

    endtask

    task body();

        uart_frame received;

        wr(env.model.baud_config,1000000);
        rd(env.model.baud_active,1000000);

        wr(env.model.control,'h08);
        wr(env.model.irq_enable,'h40);

        send_rx('hA5,0);

        rd(env.model.fifo_status,'h10000);
        rd(env.model.rx_data,'hA5);
        rd(env.model.fifo_status,0);

        send_rx('h96,1);

        rd(env.model.error_status,1);
        rd(env.model.irq_status,'h43);

        check(vif.irq===1'b1,"Parity interrupt asserted");

        rd(env.model.fifo_status,0);

        wr(env.model.error_status,1);

        check(
            env.model.error_status.get_mirrored_value()===0,
            "W1C register mirror"
        );

        rd(env.model.error_status,0);

        check(
            vif.irq===1'b1,
            "Error clear independent from IRQ clear"
        );

        wr(env.model.irq_clear,'h40);
        rd(env.model.irq_status,3);

        check(vif.irq===1'b0,"Interrupt cleared");

        send_rx('h3C,0);
        rd(env.model.rx_data,'h3C);

        wr(env.model.tx_data,'h69);

        env.tx_fifo.get(received);

        check(
            received.data===8'h69,
            "Autonomous TX monitor data"
        );

        #2000;

        check(
            env.tx_fifo.used()==0,
            "No unexpected TX frames"
        );

        $display("==============================");
        $display("INTEGRATED CHECKS: %0d",checks);
        $display("UART INTEGRATED UVM: PASS");
        $display("==============================");

    endtask

endclass

class uart_integrated_test extends uvm_test;

    `uvm_component_utils(uart_integrated_test)

    uart_integrated_env env;
    virtual uart_wire_if vif;

    function new(string n,uvm_component p);
        super.new(n,p);
    endfunction

    function void build_phase(uvm_phase phase);

        super.build_phase(phase);

        env=uart_integrated_env::type_id::create(
            "env",this);

        if(!uvm_config_db#(virtual uart_wire_if)::get(
            this,"","wire_vif",vif))
            `uvm_fatal("NOVIF","Test UART interface")

    endfunction

    task run_phase(uvm_phase phase);

        uart_integration_sequence seq;

        phase.raise_objection(this);

        #200;

        seq=uart_integration_sequence::type_id::create(
            "integration_seq");

        seq.env=env;
        seq.vif=vif;

        seq.start(env.vs);

        phase.drop_objection(this);

    endtask

endclass

endpackage

module uart_uvm_integrated_tb;

    import uvm_pkg::*;
    import uart_common_pkg::*; import uart_integrated_pkg::*;

    logic clk = 0;

    always #5 clk = ~clk;

    uart_apb_if apb(clk);

    uart_wire_if serial_bus(clk);
    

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

        .tx_serial(serial_bus.tx),
        .rx_serial(serial_bus.rx),

        .irq(serial_bus.irq)

    );

    initial begin

        repeat (5) @(negedge clk);

        apb.PRESETn = 1;

    end

    initial begin

        uvm_config_db#(virtual uart_apb_if)::set(
            null,"*","vif",apb
        );

        uvm_config_db#(virtual uart_wire_if)::set(null,"*","wire_vif",serial_bus); run_test("uart_integrated_test");

    end

    initial begin

        #10000000;

        $fatal(1,"UVM WATCHDOG TIMEOUT");

    end

endmodule


