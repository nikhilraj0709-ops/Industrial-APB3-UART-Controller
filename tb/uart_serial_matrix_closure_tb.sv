`timescale 1ns/1ps

module uart_serial_matrix_closure_tb;

    logic PCLK=0;
    logic PRESETn=0;

    logic PSEL=0;
    logic PENABLE=0;
    logic PWRITE=0;

    logic [11:0] PADDR=0;
    logic [31:0] PWDATA=0;

    wire [31:0] PRDATA;
    wire PREADY;
    wire PSLVERR;

    wire tx_serial;
    wire irq;

    // Physical serial signal loopback.
    wire rx_serial=tx_serial;

    always #5 PCLK=~PCLK;

    localparam TX_DATA     = 12'h000;
    localparam RX_DATA     = 12'h004;
    localparam CONTROL     = 12'h008;
    localparam STATUS      = 12'h00C;
    localparam FIFO_STATUS = 12'h010;
    localparam ERROR_STATUS= 12'h014;
    localparam IRQ_ENABLE  = 12'h018;
    localparam IRQ_STATUS  = 12'h01C;
    localparam IRQ_CLEAR   = 12'h020;
    localparam VERSION     = 12'h024;
    localparam BAUD_CONFIG = 12'h028;
    localparam BAUD_ACTIVE = 12'h02C;
    localparam BAUD_STATUS = 12'h030;

    uart_apb_irq_prog dut (
        .PCLK(PCLK),
        .PRESETn(PRESETn),
        .PSEL(PSEL),
        .PENABLE(PENABLE),
        .PWRITE(PWRITE),
        .PADDR(PADDR),
        .PWDATA(PWDATA),
        .PRDATA(PRDATA),
        .PREADY(PREADY),
        .PSLVERR(PSLVERR),
        .tx_serial(tx_serial),
        .rx_serial(rx_serial),
        .irq(irq)
    );

    int checks=0;
    int errors=0;

    int unsigned act[8];
    int unsigned verified[8];

    int reads=0;
    int writes=0;
    int rx_verified=0;

    int tx_rise=0;
    int tx_fall=0;

    logic prev_setup=0;
    logic prev_wait=0;
    logic prev_complete=0;

    logic [11:0] prev_addr;
    logic [31:0] prev_data;
    logic prev_write;

    logic previous_tx=1;

    logic [7:0] payload[20];

    task automatic check(
        input bit ok,
        input string description
    );

        checks++;

        if (!ok) begin

            errors++;

            $error("CHECK FAILED: %s",description);

        end

    endtask

    // Independent procedural assertion monitor.
    // Counts completed checks, not just antecedents.

    always @(posedge PCLK) begin

        if (!PRESETn) begin

            prev_setup=0;
            prev_wait=0;
            prev_complete=0;

            previous_tx=1;

        end
        else begin

            // A0: Access requires select.

            if (PENABLE) begin

                act[0]++;

                if (PSEL===1'b1)
                    verified[0]++;
                else
                    $fatal(1,"A0 ACCESS WITHOUT SELECT");

            end

            // A1: Setup must advance to access.

            if (prev_setup) begin

                if (
                    PSEL &&
                    PENABLE &&
                    PADDR===prev_addr &&
                    PWRITE===prev_write &&
                    PWDATA===prev_data
                )
                    verified[1]++;
                else
                    $fatal(1,"A1 SETUP TRANSITION FAILURE");

            end

            // A2: Preserve APB request during wait.

            if (prev_wait) begin

                if (
                    PSEL &&
                    PENABLE &&
                    PADDR===prev_addr &&
                    PWRITE===prev_write &&
                    PWDATA===prev_data
                )
                    verified[2]++;
                else
                    $fatal(1,"A2 WAIT STABILITY FAILURE");

            end

            // A3: Completed transfer exits access.

            if (prev_complete) begin

                if (PENABLE===1'b0)
                    verified[3]++;
                else
                    $fatal(1,"A3 ACCESS EXIT FAILURE");

            end

            // A4: Error only on completed transfer.

            if (PSLVERR) begin

                act[4]++;

                if (PSEL && PENABLE && PREADY)
                    verified[4]++;
                else
                    $fatal(1,"A4 INVALID ERROR PHASE");

            end

            // A5: APB response must be known.

            if (PSEL && PENABLE) begin

                act[5]++;

                if ((^{PREADY,PSLVERR}) !== 1'bx)
                    verified[5]++;
                else
                    $fatal(1,"A5 UNKNOWN APB RESPONSE");

            end

            // A6: Only TX_DATA writes may stall.

            if (PSEL && PENABLE && !PREADY) begin

                act[6]++;

                if (PWRITE && PADDR==TX_DATA)
                    verified[6]++;
                else
                    $fatal(1,"A6 UNEXPECTED APB WAIT");

            end

            // A7: Completed reads must return
            // known data when no error is reported.

            if (
                PSEL && PENABLE && PREADY &&
                !PWRITE && !PSLVERR
            ) begin

                act[7]++;

                if ((^PRDATA) !== 1'bx)
                    verified[7]++;
                else
                    $fatal(1,"A7 UNKNOWN READ DATA");

            end

            prev_setup=PSEL && !PENABLE;

            prev_wait=PSEL && PENABLE && !PREADY;

            prev_complete=PSEL && PENABLE && PREADY;

            if(prev_setup)
                act[1]++;

            if(prev_wait)
                act[2]++;

            if(prev_complete)
                act[3]++;

            prev_addr=PADDR;
            prev_write=PWRITE;
            prev_data=PWDATA;

            if(previous_tx===1'b0 && tx_serial===1'b1)
                tx_rise++;

            if(previous_tx===1'b1 && tx_serial===1'b0)
                tx_fall++;

            previous_tx=tx_serial;

        end

    end

    task automatic transfer(
        input bit write_access,
        input logic [11:0] address,
        input logic [31:0] data,
        output logic [31:0] response,
        output logic bus_error
    );

        int timeout_cycles;

        timeout_cycles=0;

        @(negedge PCLK);

        PSEL=1;
        PENABLE=0;
        PWRITE=write_access;
        PADDR=address;
        PWDATA=data;

        @(negedge PCLK);

        PENABLE=1;

        do begin

            @(posedge PCLK);

            timeout_cycles++;

            if(timeout_cycles>200000)
                $fatal(1,"APB TIMEOUT");

        end while(PREADY!==1'b1);

        response=PRDATA;
        bus_error=PSLVERR;

        if(write_access)
            writes++;
        else
            reads++;

        @(negedge PCLK);

        PSEL=0;
        PENABLE=0;

    endtask

    task automatic write_reg(
        input logic [11:0] address,
        input logic [31:0] data,
        input bit expected_error=0
    );

        logic [31:0] response;
        logic actual_error;

        transfer(
            1,address,data,response,actual_error
        );

        check(
            actual_error===expected_error,
            $sformatf(
                "WRITE %h DATA %h ERROR %b EXPECTED %b",
                address,data,actual_error,expected_error
            )
        );

    endtask

    task automatic read_reg(
        input logic [11:0] address,
        output logic [31:0] data,
        input bit expected_error=0
    );

        logic actual_error;

        transfer(
            0,address,0,data,actual_error
        );

        check(
            actual_error===expected_error,
            $sformatf(
                "READ %h ERROR %b EXPECTED %b",
                address,actual_error,expected_error
            )
        );

    endtask

    task automatic read_compare(
        input logic [11:0] address,
        input logic [31:0] expected
    );

        logic [31:0] data;

        read_reg(address,data);

        check(
            data===expected,
            $sformatf(
                "REGISTER %h EXPECTED %h ACTUAL %h",
                address,expected,data
            )
        );

    endtask

    task automatic receive_byte(
        input logic [7:0] expected
    );

        logic [31:0] data;
        int polls;

        polls=0;

        do begin

            read_reg(FIFO_STATUS,data);

            polls++;

            if(polls>100000)
                $fatal(1,"RX FIFO TIMEOUT");

        end while(data[31:16]==0);

        read_reg(RX_DATA,data);

        check(
            data[7:0]===expected,
            $sformatf(
                "LOOPBACK EXPECTED %h ACTUAL %h",
                expected,data[7:0]
            )
        );

        rx_verified++;

    endtask

    
    // Internal safety verification.

    `define TXF dut.u_buffered.u_tx_fifo
    `define RXF dut.u_buffered.u_rx_fifo
    `define BDG dut.u_buffered.u_uart_core.u_baud_gen

    int unsigned safety_hits[16] = '{default:0};

    int unsigned tx_expected_count=0;
    int unsigned rx_expected_count=0;

    logic baud_previous_valid=0;
    logic baud_previous_allowed=0;

    logic [31:0] baud_previous_value=0;
    logic [31:0] baud_previous_request=0;

    logic tx_push;
    logic tx_pop;

    logic rx_push;
    logic rx_pop;

    task automatic safety_check(
        input int index,
        input logic condition,
        input string description
    );

        if(condition !== 1'b1)
            $fatal(1,
                "INTERNAL SAFETY S%0d FAILED: %s",
                index,description
            );

        safety_hits[index]++;

    endtask

    always @(posedge PCLK) begin

        if(!PRESETn) begin

            tx_expected_count=0;
            rx_expected_count=0;

            baud_previous_valid=0;

        end
        else begin

            // S0: TX occupancy within configured depth.

            safety_check(
                0,
                `TXF.count <= 16,
                "TX FIFO occupancy bound"
            );

            // S1: RX occupancy within configured depth.

            safety_check(
                1,
                `RXF.count <= 16,
                "RX FIFO occupancy bound"
            );

            // S2/S3: Independent occupancy accounting.

            safety_check(
                2,
                `TXF.count == tx_expected_count,
                "TX FIFO count accounting"
            );

            safety_check(
                3,
                `RXF.count == rx_expected_count,
                "RX FIFO count accounting"
            );

            // S4/S5: Full and empty flags.

            safety_check(
                4,
                (`TXF.full == (`TXF.count==16)) &&
                (`TXF.empty == (`TXF.count==0)),
                "TX FIFO flag consistency"
            );

            safety_check(
                5,
                (`RXF.full == (`RXF.count==16)) &&
                (`RXF.empty == (`RXF.count==0)),
                "RX FIFO flag consistency"
            );

            tx_push=`TXF.wr_en && `TXF.wr_ready;
            tx_pop =`TXF.rd_en && `TXF.rd_valid;

            rx_push=`RXF.wr_en && `RXF.wr_ready;
            rx_pop =`RXF.rd_en && `RXF.rd_valid;

            // S6: TX accepted write.

            if(tx_push) begin

                safety_check(
                    6,
                    (`TXF.count < 16) || tx_pop,
                    "TX write capacity protection"
                );

            end

            // S7: TX accepted read.

            if(tx_pop) begin

                safety_check(
                    7,
                    `TXF.count > 0,
                    "TX read empty protection"
                );

            end

            // S8: RX accepted write.

            if(rx_push) begin

                safety_check(
                    8,
                    (`RXF.count < 16) || rx_pop,
                    "RX write capacity protection"
                );

            end

            // S9: RX accepted read.

            if(rx_pop) begin

                safety_check(
                    9,
                    `RXF.count > 0,
                    "RX read empty protection"
                );

            end

            case({tx_push,tx_pop})

                2'b10: tx_expected_count++;

                2'b01: tx_expected_count--;

                default: ;

            endcase

            case({rx_push,rx_pop})

                2'b10: rx_expected_count++;

                2'b01: rx_expected_count--;

                default: ;

            endcase

            // S10: TX FIFO backpressure.

            if(`TXF.full && !tx_pop) begin

                safety_check(
                    10,
                    !`TXF.wr_ready,
                    "TX full backpressure"
                );

            end

            // S11: IRQ mask relationship.

            safety_check(
                11,
                irq == (|(dut.irq_status &
                          dut.irq_enable)),
                "IRQ mask relationship"
            );

            // S12: Enabled pending interrupt.

            if(|(dut.irq_status & dut.irq_enable)) begin

                safety_check(
                    12,
                    irq,
                    "Enabled IRQ assertion"
                );

            end

            // S13: Pending sources masked off.

            if((|dut.irq_status) &&
               !(|(dut.irq_status & dut.irq_enable))) begin

                safety_check(
                    13,
                    !irq,
                    "Masked IRQ suppression"
                );

            end

            // S14/S15: Baud update acceptance
            // and rejected configuration stability.

            if(baud_previous_valid) begin

                if(baud_previous_allowed) begin

                    safety_check(
                        14,
                        `BDG.active_baud ==
                            baud_previous_request,
                        "Accepted baud update"
                    );

                end
                else begin

                    safety_check(
                        15,
                        `BDG.active_baud ==
                            baud_previous_value,
                        "Rejected baud preserves active rate"
                    );

                end

            end

            baud_previous_valid =
                `BDG.cfg_valid;

            baud_previous_allowed =
                `BDG.cfg_allowed;

            baud_previous_value =
                `BDG.active_baud;

            baud_previous_request =
                `BDG.cfg_baud;

        end

    end

    task automatic report_internal_safety();

        int covered=0;

        for(int i=0;i<16;i++) begin

            $display(
                "INTERNAL_CHECK S%0d HITS=%0d",
                i,safety_hits[i]
            );

            if(safety_hits[i]>0)
                covered++;
            else
                $error(
                    "S%0d DID NOT ACTIVATE",i
                );

        end

        if(covered!=16)
            $fatal(1,
                "INTERNAL ACTIVATION INCOMPLETE"
            );

        $display(
            "INTERNAL SAFETY CHECKERS: 16/16 PASS"
        );

    endtask

    initial begin : test_main

        logic [31:0] data;

        foreach(act[i]) begin

            act[i]=0;
            verified[i]=0;

        end

        repeat(10) @(negedge PCLK);

        PRESETn=1;

        repeat(10) @(negedge PCLK);

        $display("PHASE 1: RESET AND REGISTER CHECKS");

        read_compare(VERSION,32'h00010002);

        read_compare(CONTROL,0);

        read_compare(STATUS,32'h1550);

        read_compare(FIFO_STATUS,0);

        read_compare(ERROR_STATUS,0);

        read_compare(IRQ_ENABLE,0);

        read_compare(BAUD_ACTIVE,115200);

        $display("PHASE 2: APB NEGATIVE OPERATIONS");

        read_reg(RX_DATA,data,1);

        read_reg(12'hFFC,data,1);

        write_reg(12'hFFC,32'hA5A55A5A,1);

        write_reg(BAUD_CONFIG,0,1);

        write_reg(BAUD_CONFIG,6250001,1);

        read_compare(BAUD_ACTIVE,115200);

        $display("PHASE 3: PROGRAMMABLE BAUD");

        write_reg(BAUD_CONFIG,1000000);

        read_compare(BAUD_ACTIVE,1000000);

        read_compare(BAUD_STATUS,1);

        // 8N1 configuration.

        write_reg(CONTROL,0);

        // Enable RX available interrupt.

        write_reg(IRQ_ENABLE,32'h8);

        $display("PHASE 4: FULL DUPLEX FIFO STRESS");

        payload[0]=8'h00;
        payload[1]=8'hFF;

        for(int i=0;i<8;i++) begin

            payload[i+2]=8'h01 << i;

            payload[i+10]=~(8'h01 << i);

        end

        payload[18]=8'h55;
        payload[19]=8'hAA;

        // More writes than TX FIFO capacity.
        // This must activate APB backpressure.

        for(int i=0;i<20;i++) begin

            write_reg(TX_DATA,{24'd0,payload[i]});

        end

        // Serial transmitter is still active.

        read_compare(BAUD_STATUS,0);

        write_reg(BAUD_CONFIG,9600,1);

        read_compare(BAUD_ACTIVE,1000000);

        read_reg(IRQ_STATUS,data);

        check(
            data[3]===1'b1,
            "RX AVAILABLE RAW INTERRUPT"
        );

        check(
            irq===1'b1,
            "RX AVAILABLE MASKED INTERRUPT"
        );

        $display("PHASE 5: INDEPENDENT RX DATA CHECKS");

        for(int i=0;i<20;i++) begin

            receive_byte(payload[i]);

        end

        repeat(300) @(negedge PCLK);

        read_compare(FIFO_STATUS,0);

        read_compare(ERROR_STATUS,0);

        check(
            irq===1'b0,
            "RX INTERRUPT DEASSERTS AFTER DRAIN"
        );

        read_compare(BAUD_STATUS,1);

        $display("PHASE 6: IRQ MASK AND REGISTER TRANSITIONS");

        for(int i=0;i<11;i++) begin

            write_reg(IRQ_ENABLE,32'h1 << i);

            read_compare(IRQ_ENABLE,32'h1 << i);

        end

        write_reg(IRQ_ENABLE,32'h7FF);

        read_compare(IRQ_ENABLE,32'h7FF);

        write_reg(IRQ_ENABLE,0);

        read_compare(IRQ_ENABLE,0);

        write_reg(IRQ_CLEAR,32'h7FF);

        write_reg(ERROR_STATUS,32'h1F);

        read_compare(ERROR_STATUS,0);

        write_reg(BAUD_CONFIG,230400);

        read_compare(BAUD_ACTIVE,230400);

        
        // Additional register coverage.

        $display("PHASE 7A: CONTROL REGISTER MATRIX");

        for(int c=0;c<64;c++) begin

            write_reg(CONTROL,c);
            read_compare(CONTROL,c);

        end

        write_reg(CONTROL,0);

        // Illegal access permissions.

        $display("PHASE 7B: APB ACCESS PERMISSIONS");

        write_reg(RX_DATA,32'hFFFFFFFF,1);
        write_reg(STATUS,32'hFFFFFFFF,1);
        write_reg(FIFO_STATUS,32'hFFFFFFFF,1);
        write_reg(IRQ_STATUS,32'hFFFFFFFF,1);
        write_reg(VERSION,32'hFFFFFFFF,1);
        write_reg(BAUD_ACTIVE,32'hFFFFFFFF,1);
        write_reg(BAUD_STATUS,32'hFFFFFFFF,1);

        read_reg(TX_DATA,data,1);
        read_reg(IRQ_CLEAR,data,1);

        // Sweep every unmapped aligned address.

        for(int a=52;a<4096;a+=4) begin

            read_reg(12'(a),data,1);

            write_reg(
                12'(a),
                32'hFFFFFFFF,
                1
            );

        end

        // Exercise misaligned addresses.

        for(int a=0;a<52;a++) begin

            if((a%4)!=0) begin

                read_reg(12'(a),data,1);

                write_reg(
                    12'(a),
                    32'hAAAAAAAA,
                    1
                );

            end

        end

        // Serial data and format cross coverage.
        // Matching TX and RX configurations.

        $display("PHASE 7C: EXHAUSTIVE SERIAL MATRIX");

        write_reg(BAUD_CONFIG,1000000);

        read_compare(BAUD_ACTIVE,1000000);

        begin

            int frames;
            int formats;
            logic [5:0] ctrl;
            logic [2:0] fmt;

            frames=0;
            formats=0;

            for(int stop=0;stop<2;stop++) begin

                for(int parity=0;parity<4;parity++) begin

                    fmt={1'(stop),2'(parity)};

                    ctrl={fmt,fmt};

                    write_reg(CONTROL,{26'd0,ctrl});

                    read_compare(
                        CONTROL,
                        {26'd0,ctrl}
                    );

                    for(int d=0;d<256;d++) begin

                        write_reg(TX_DATA,32'(d));

                        receive_byte(8'(d));

                        // Ensure the current TX and
                        // RX frame has fully completed.

                        repeat(300) @(negedge PCLK);

                        frames++;

                    end

                    read_compare(FIFO_STATUS,0);

                    read_compare(ERROR_STATUS,0);

                    read_compare(BAUD_STATUS,1);

                    formats++;

                    $display(
                        "SERIAL_FORMAT PARITY=%0d STOP_BITS=%0d BYTES=256 PASS",
                        parity,stop+1
                    );

                end

            end

            check(
                frames==2048,
                "SERIAL MATRIX FRAME COUNT"
            );

            check(
                formats==8,
                "SERIAL MATRIX FORMAT COUNT"
            );

            $display(
                "SERIAL_MATRIX FRAMES=%0d FORMATS=%0d",
                frames,formats
            );

        end

        write_reg(CONTROL,0);

        read_compare(FIFO_STATUS,0);

        read_compare(ERROR_STATUS,0);

        $display("PHASE 7: ASSERTION ACTIVATION REVIEW");


        repeat(10) @(negedge PCLK);

        for(int i=0;i<8;i++) begin

            $display(
                "ASSERTION_ACTIVATION A%0d ACTIVATED=%0d VERIFIED=%0d",
                i,act[i],verified[i]
            );

            check(
                act[i]>0,
                $sformatf("A%0d NON-VACUOUS ACTIVATION",i)
            );

            check(
                act[i]==verified[i],
                $sformatf("A%0d COMPLETION COUNT",i)
            );

        end

        check(tx_rise>0,"TX 0 TO 1 TRANSITIONS");

        check(tx_fall>0,"TX 1 TO 0 TRANSITIONS");

        check(
            rx_verified==2068,
            "ALL LOOPBACK DATA VERIFIED"
        );

        $display("======================================");
        $display("APB READS: %0d",reads);
        $display("APB WRITES: %0d",writes);
        $display("APB WAIT CYCLES: %0d",act[2]);
        $display("RX BYTES VERIFIED: %0d",rx_verified);
        $display("TX RISING TRANSITIONS: %0d",tx_rise);
        $display("TX FALLING TRANSITIONS: %0d",tx_fall);
        $display("TOTAL CHECKS: %0d",checks);
        $display("TOTAL ERRORS: %0d",errors);

        if(errors!=0)
            $fatal(1,"INDUSTRIAL ACTIVATION TEST FAILED");

        $display("NON-VACUOUS APB CHECKERS: 8/8 PASS");
        report_internal_safety();
        $display("UART SERIAL MATRIX CLOSURE: PASS");
        $display("======================================");

        $finish;

    end

    initial begin

        #50000000;

        $fatal(1,"GLOBAL WATCHDOG TIMEOUT");

    end

endmodule


