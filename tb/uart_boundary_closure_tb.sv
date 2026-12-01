`timescale 1ns/1ps

module fifo_boundary_check #(
    parameter W=8,
    parameter D=16
)(
    output bit finished
);

    bit clk=0;
    always #5 clk=~clk;

    bit rst_n=0;
    bit wr_en=0;
    bit rd_en=0;

    logic [W-1:0] wr_data=0;
    wire [W-1:0] rd_data;

    wire wr_ready,rd_valid;
    wire full,empty;
    wire almost_full,almost_empty;
    wire overflow,underflow;

    wire [$clog2(D+1)-1:0] count;

    logic [W-1:0] model[$];

    int checks=0;

    int full_swap=0;
    int empty_swap=0;
    int overflow_hits=0;
    int underflow_hits=0;

    uart_sync_fifo #(
        .DATA_WIDTH(W),
        .DEPTH(D)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .wr_data(wr_data),
        .wr_en(wr_en),
        .wr_ready(wr_ready),
        .rd_data(rd_data),
        .rd_en(rd_en),
        .rd_valid(rd_valid),
        .full(full),
        .empty(empty),
        .almost_full(almost_full),
        .almost_empty(almost_empty),
        .count(count),
        .overflow(overflow),
        .underflow(underflow)
    );

    task automatic verify(
        input logic ok,
        input string msg
    );
        if(ok!==1'b1)
            $fatal(1,"FIFO W=%0d D=%0d: %s",
                W,D,msg);
        checks++;
    endtask

    task automatic cycle(
        input bit w,
        input bit r,
        input logic [W-1:0] data
    );

        bit accept_read;
        bit accept_write;
        bit expected_overflow;
        bit expected_underflow;
        logic [W-1:0] popped;

        @(negedge clk);

        wr_en=w;
        rd_en=r;
        wr_data=data;

        #1;

        accept_read=r && model.size()>0;

        accept_write=w &&
            (model.size()<D || accept_read);

        expected_overflow=w && !accept_write;
        expected_underflow=r && !accept_read;

        verify(
            rd_valid==(model.size()>0),
            "Read availability"
        );

        verify(
            wr_ready==(
                model.size()<D || accept_read
            ),
            "Write availability"
        );

        if(model.size()==D && w && r)
            full_swap++;

        if(model.size()==0 && w && r)
            empty_swap++;

        if(accept_read)
            verify(
                rd_data===model[0],
                "FIFO data ordering"
            );
        else if(model.size()==0)
            verify(rd_data===0,"Empty data zero");

        @(posedge clk);

        if(accept_read)
            popped=model.pop_front();

        if(accept_write)
            model.push_back(data);

        #1;

        verify(count==model.size(),"Occupancy");

        verify(full==(model.size()==D),"Full flag");

        verify(empty==(model.size()==0),"Empty flag");

        verify(
            almost_full==(model.size()>=D-1),
            "Almost full flag"
        );

        verify(
            almost_empty==(model.size()<=1),
            "Almost empty flag"
        );

        verify(
            overflow===expected_overflow,
            "Overflow event"
        );

        verify(
            underflow===expected_underflow,
            "Underflow event"
        );

        if(expected_overflow)
            overflow_hits++;

        if(expected_underflow)
            underflow_hits++;

    endtask

    initial begin

        finished=0;

        repeat(3) @(negedge clk);
        rst_n=1;

        cycle(0,0,0);
        cycle(0,1,0);
        cycle(1,1,'1);
        cycle(0,1,0);

        // Fill every memory location.

        for(int i=0;i<D;i++)
            cycle(1,0,'0);

        cycle(1,0,'1);

        // Simultaneous operations at full occupancy.
        // Exercise both pointer wraps and all bits.

        for(int i=0;i<W;i++) begin

            repeat(D)
                cycle(1,1,W'(1)<<i);

            repeat(D)
                cycle(1,1,~(W'(1)<<i));

        end

        repeat(D)
            cycle(1,1,'1);

        repeat(D)
            cycle(1,1,'0);

        repeat(D)
            cycle(0,1,0);

        cycle(0,1,0);

        // Mixed operations, including idle cycles.

        repeat(1000)
            cycle(
                $urandom_range(0,1),
                $urandom_range(0,1),
                W'($urandom)
            );

        while(model.size()>0)
            cycle(0,1,0);

        verify(full_swap>0,"Full simultaneous");
        verify(empty_swap>0,"Empty simultaneous");
        verify(overflow_hits>0,"Overflow exercised");
        verify(underflow_hits>0,"Underflow exercised");

        // Reset while data are queued.

        cycle(1,0,'1);
        cycle(1,0,'0);

        @(negedge clk);
        rst_n=0;
        wr_en=0;
        rd_en=0;

        model.delete();

        repeat(3) @(negedge clk);

        verify(count==0,"Reset occupancy");
        verify(empty,"Reset empty flag");

        rst_n=1;

        cycle(1,0,'1);
        cycle(0,1,0);

        @(negedge clk);
        wr_en=0;
        rd_en=0;

        $display(
            "FIFO_BOUNDARY W=%0d D=%0d CHECKS=%0d FULL_SWAP=%0d EMPTY_SWAP=%0d OVERFLOW=%0d UNDERFLOW=%0d PASS",
            W,D,checks,full_swap,empty_swap,
            overflow_hits,underflow_hits
        );

        finished=1;

    end

endmodule


module baud_boundary_check(output bit finished);

    bit clk=0;
    always #5 clk=~clk;

    bit rst_n=0;
    bit cfg_valid=0;
    bit cfg_idle=0;

    logic [31:0] cfg_baud=0;

    wire cfg_allowed;
    wire cfg_applied;
    wire cfg_rejected;

    wire [31:0] active_baud;
    wire baud_tick,os_tick;

    int checks=0;
    int accepted=0;
    int rejected=0;

    longint unsigned phase_model=0;
    int os_model=0;

    logic [31:0] rate_model=115200;

    bit expected_os;
    bit expected_baud;
    bit expected_applied;
    bit expected_rejected;
    bit allowed;

    uart_baud_programmable dut (
        .clk(clk),
        .rst_n(rst_n),
        .cfg_valid(cfg_valid),
        .cfg_baud(cfg_baud),
        .cfg_idle(cfg_idle),
        .cfg_allowed(cfg_allowed),
        .cfg_applied(cfg_applied),
        .cfg_rejected(cfg_rejected),
        .active_baud(active_baud),
        .baud_tick(baud_tick),
        .os_tick(os_tick)
    );

    always @(posedge clk) begin

        expected_os=0;
        expected_baud=0;
        expected_applied=0;
        expected_rejected=0;

        allowed=rst_n && cfg_idle &&
                cfg_baud!=0 &&
                cfg_baud<=6250000;

        if(!rst_n) begin

            phase_model=0;
            os_model=0;
            rate_model=115200;

        end
        else if(cfg_valid && allowed) begin

            rate_model=cfg_baud;
            phase_model=0;
            os_model=0;
            expected_applied=1;
            accepted++;

        end
        else begin

            expected_rejected=cfg_valid;

            if(cfg_valid)
                rejected++;

            phase_model=phase_model+
                16*longint'(rate_model);

            if(phase_model>=100000000) begin

                phase_model-=100000000;
                expected_os=1;

                os_model++;

                if(os_model==16) begin

                    os_model=0;
                    expected_baud=1;

                end

            end

        end

        #1;

        if(
            active_baud!==rate_model ||
            os_tick!==expected_os ||
            baud_tick!==expected_baud ||
            cfg_applied!==expected_applied ||
            cfg_rejected!==expected_rejected ||
            cfg_allowed!==allowed
        )
            $fatal(1,"BAUD REFERENCE MODEL MISMATCH");

        checks++;

    end

    task automatic request_rate(
        input logic [31:0] rate,
        input bit idle
    );

        @(negedge clk);
        cfg_valid=1;
        cfg_idle=idle;
        cfg_baud=rate;

        @(negedge clk);
        cfg_valid=0;

    endtask

    initial begin

        finished=0;

        repeat(4) @(negedge clk);
        rst_n=1;

        request_rate(6250000,1);
        repeat(1000) @(negedge clk);

        request_rate(6249999,1);
        repeat(1000) @(negedge clk);

        request_rate(6250001,1);
        request_rate(0,1);
        request_rate(32'hFFFFFFFF,1);
        request_rate(9600,0);

        repeat(1000) @(negedge clk);

        request_rate(1,1);
        repeat(1000) @(negedge clk);

        for(int i=0;i<22;i++) begin

            request_rate(32'd1<<i,1);
            repeat(100) @(negedge clk);

        end

        request_rate(115200,1);
        repeat(10000) @(negedge clk);

        rst_n=0;
        repeat(4) @(negedge clk);

        rst_n=1;
        repeat(1000) @(negedge clk);

        if(accepted!=26 || rejected!=4)
            $fatal(1,"BAUD REQUEST COUNT MISMATCH");

        $display(
            "BAUD_BOUNDARY CHECKS=%0d ACCEPTED=%0d REJECTED=%0d PASS",
            checks,accepted,rejected
        );

        finished=1;

    end

endmodule


module uart_boundary_closure_tb;

    wire done_tx,done_rx,done_odd,done_baud;

    fifo_boundary_check #(.W(11),.D(16))
        tx_test(done_tx);

    fifo_boundary_check #(.W(8),.D(16))
        rx_test(done_rx);

    fifo_boundary_check #(.W(8),.D(5))
        odd_depth_test(done_odd);

    baud_boundary_check
        baud_test(done_baud);

    initial begin

        wait(done_tx && done_rx &&
             done_odd && done_baud);

        $display("FIFO BOUNDARY TESTS: 3/3 PASS");
        $display("BAUD BOUNDARY TEST: PASS");
        $display("UART BOUNDARY CLOSURE: PASS");

        $finish;

    end

    initial begin
        #2000000;
        $fatal(1,"WATCHDOG TIMEOUT");
    end

endmodule
