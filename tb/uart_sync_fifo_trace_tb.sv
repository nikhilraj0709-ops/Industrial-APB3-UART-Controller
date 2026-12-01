`timescale 1ns / 1ps

module fifo_trace_case #(

    parameter int DATA_WIDTH = 8,
    parameter int DEPTH = 16,
    parameter int RANDOM_CYCLES = 10000,

    localparam int CW = $clog2(DEPTH+1)

)(

    output logic done = 0

);

    logic clk = 0;
    logic rst_n = 0;

    logic [DATA_WIDTH-1:0] wr_data = 0;
    logic [DATA_WIDTH-1:0] rd_data;

    logic wr_en = 0;
    logic rd_en = 0;

    logic wr_ready;
    logic rd_valid;

    logic full;
    logic empty;

    logic almost_full;
    logic almost_empty;

    logic [CW-1:0] count;

    logic overflow;
    logic underflow;

    always #5 clk = ~clk;

    uart_sync_fifo #(

        .DATA_WIDTH(DATA_WIDTH),
        .DEPTH(DEPTH)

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


    // Trace the first failing configuration.
    // Observe memory before and after the clock edge.

    generate
        if (DEPTH == 2 && DATA_WIDTH == 8) begin : g_trace

            always @(posedge clk) begin

                if (rst_n) begin

                    $display(
                        "TRACE PRE T=%0t COUNT=%0d WP=%0d RP=%0d WE=%b RE=%b WF=%b RF=%b WD=%h RD=%h M0=%h M1=%h",
                        $time,
                        count,
                        dut.wr_ptr,
                        dut.rd_ptr,
                        wr_en,
                        rd_en,
                        dut.wr_fire,
                        dut.rd_fire,
                        wr_data,
                        rd_data,
                        dut.mem[0],
                        dut.mem[1]
                    );

                    if (dut.wr_fire &&
                        ((^wr_data) === 1'bx))

                        $fatal(1,
                            "ROOT CAUSE: UNKNOWN ACCEPTED WRITE DATA");

                    #1;

                    $display(
                        "TRACE POST T=%0t COUNT=%0d WP=%0d RP=%0d RD=%h M0=%h M1=%h",
                        $time,
                        count,
                        dut.wr_ptr,
                        dut.rd_ptr,
                        rd_data,
                        dut.mem[0],
                        dut.mem[1]
                    );

                end

            end

        end
    endgenerate


    // Independent software reference queue

    logic [DATA_WIDTH-1:0] model[$];

    int checked_cycles = 0;
    int random_checked = 0;

    int accepted_writes = 0;
    int accepted_reads = 0;

    int overflow_events = 0;
    int underflow_events = 0;

    int simultaneous_events = 0;
    int full_replace_events = 0;
    int empty_rw_events = 0;

    int discarded_on_reset = 0;
    int reset_events = 0;

    bit [DEPTH:0] occupancy_mask = '0;

    bit [3:0] request_mask = '0;

    int unsigned rng =
        32'h1234ABCD ^ DEPTH ^ (DATA_WIDTH << 16);

    function automatic int unsigned next_random();

        rng = rng ^ (rng << 13);
        rng = rng ^ (rng >> 17);
        rng = rng ^ (rng << 5);

        return rng;

    endfunction

    // Functional coverage

    covergroup cg_fifo with function sample(
        int occupancy,
        bit write_request,
        bit read_request
    );

        option.per_instance = 1;

        cp_occupancy: coverpoint occupancy {
            bins levels[] = {[0:DEPTH]};
        }

        cp_write: coverpoint write_request;

        cp_read: coverpoint read_request;

        operation_cross:
            cross cp_write, cp_read;

        occupancy_operation_cross:
            cross cp_occupancy, cp_write, cp_read;

    endgroup

    cg_fifo fifo_cov = new();

    bit [(DEPTH+1)*4-1:0] cross_mask = '0;

    // Assertions

    A01_COUNT_RANGE:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            count <= DEPTH
        )
        else $error("A01: FIFO count out of range");

    A02_FULL:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            full == (count == DEPTH)
        )
        else $error("A02: Incorrect full flag");

    A03_EMPTY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            empty == (count == 0)
        )
        else $error("A03: Incorrect empty flag");

    A04_VALID:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            rd_valid == !empty
        )
        else $error("A04: Incorrect read valid");

    A05_READY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            wr_ready ==
                (!full || (rd_en && rd_valid))
        )
        else $error("A05: Incorrect write ready");

    A06_OVERFLOW:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            (wr_en && !wr_ready) |=> overflow
        )
        else $error("A06: Missing overflow event");

    A07_UNDERFLOW:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            (rd_en && !rd_valid) |=> underflow
        )
        else $error("A07: Missing underflow event");

    A08_STABILITY:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            rd_valid && !rd_en
                |=> $stable(rd_data)
        )
        else $error("A08: Unconsumed data changed");

    A09_RESET:
        assert property (
            @(posedge clk)
            !rst_n |=>
                (empty && !full &&
                 count == 0 &&
                 !overflow && !underflow)
        )
        else $error("A09: FIFO reset failure");

    A10_FLAGS:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            !(full && empty)
        )
        else $error("A10: Full and empty both asserted");

    
    int unknown_discrepancies = 0;

    // Independent four-state X/Z detection.
    // Reduction XOR returns X if any bit is X or Z.

    A11_KNOWN:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            (^{count, full, empty,
               almost_full, almost_empty,
               wr_ready, rd_valid, rd_data,
               overflow, underflow}) !== 1'bx
        )
        else $fatal(1,
            "A11: Actual unknown FIFO output detected");

    // Compare original checker against
    // independently sampled four-state values.

    A11_DIAGNOSTIC:
        assert property (
            @(posedge clk) disable iff (!rst_n)
            !$isunknown({
                count, full, empty,
                almost_full, almost_empty,
                wr_ready, rd_valid,
                rd_data, overflow, underflow
            })
        )
        else begin

            if ((^{
                $sampled(count),
                $sampled(full),
                $sampled(empty),
                $sampled(almost_full),
                $sampled(almost_empty),
                $sampled(wr_ready),
                $sampled(rd_valid),
                $sampled(rd_data),
                $sampled(overflow),
                $sampled(underflow)
            }) === 1'bx)

                $fatal(1,
                    "A11: Confirmed sampled X/Z value");

            else begin

                unknown_discrepancies++;

                if (unknown_discrepancies <= 3)

                    $display(
                        "A11 CHECKER DISAGREEMENT: DEPTH=%0d COUNT=%b DATA=%b FLAGS=%b%b%b%b READY=%b VALID=%b ERRORS=%b%b",
                        DEPTH,
                        $sampled(count),
                        $sampled(rd_data),
                        $sampled(full),
                        $sampled(empty),
                        $sampled(almost_full),
                        $sampled(almost_empty),
                        $sampled(wr_ready),
                        $sampled(rd_valid),
                        $sampled(overflow),
                        $sampled(underflow)
                    );

            end

        end


    // Compare all combinational outputs

    task automatic check_status;

        int size_now;
        bit expected_valid;
        bit expected_ready;

        logic [DATA_WIDTH-1:0] expected_data;

        size_now = model.size();

        expected_valid = (size_now != 0);

        expected_ready =
            (size_now < DEPTH) ||
            (rd_en && expected_valid);

        expected_data = '0;

        if (size_now != 0)
            expected_data = model[0];

        if (int'(count) != size_now ||
            full !== (size_now == DEPTH) ||
            empty !== (size_now == 0) ||
            almost_full !==
                (size_now >= DEPTH-1) ||
            almost_empty !==
                (size_now <= 1) ||
            rd_valid !== expected_valid ||
            wr_ready !== expected_ready ||
            rd_data !== expected_data)

            $fatal(1,
                "FIFO STATUS MISMATCH: WIDTH=%0d DEPTH=%0d EXPECTED_COUNT=%0d ACTUAL_COUNT=%0d",
                DATA_WIDTH, DEPTH,
                size_now, count);

    endtask

    // Single transaction cycle

    task automatic step(

        input bit write_request,
        input bit read_request,

        input logic [DATA_WIDTH-1:0] value

    );

        bit expected_write;
        bit expected_read;

        bit expected_overflow;
        bit expected_underflow;

        int old_size;

        logic [DATA_WIDTH-1:0] popped;

        @(negedge clk);

        wr_en = write_request;
        rd_en = read_request;
        wr_data = value;

        #1;

        check_status();

        old_size = model.size();

        expected_read =
            read_request && (old_size != 0);

        expected_write =
            write_request &&
            ((old_size < DEPTH) || expected_read);

        expected_overflow =
            write_request && !expected_write;

        expected_underflow =
            read_request && !expected_read;

        occupancy_mask[old_size] = 1;

        request_mask[
            int'(write_request)*2 +
            int'(read_request)
        ] = 1;

        cross_mask[
            old_size*4 +
            int'(write_request)*2 +
            int'(read_request)
        ] = 1;

        fifo_cov.sample(
            old_size,
            write_request,
            read_request
        );

        @(posedge clk);

        if (expected_read) begin

            popped = model.pop_front();

            if (rd_data !== popped)

                $fatal(1,
                    "FIFO ORDERING FAILED: DEPTH=%0d EXPECTED=%h ACTUAL=%h",
                    DEPTH, popped, rd_data);

            accepted_reads++;

        end

        if (expected_write) begin

            model.push_back(value);

            accepted_writes++;

        end

        if (expected_overflow)
            overflow_events++;

        if (expected_underflow)
            underflow_events++;

        if (expected_read && expected_write)
            simultaneous_events++;

        if (old_size == DEPTH &&
            expected_read && expected_write)
            full_replace_events++;

        if (old_size == 0 &&
            write_request && read_request)
            empty_rw_events++;

        #1;

        check_status();

        if (overflow !== expected_overflow ||
            underflow !== expected_underflow)

            $fatal(1,
                "FIFO ERROR EVENT MISMATCH: DEPTH=%0d",
                DEPTH);

        checked_cycles++;

    endtask

    // Reset without initializing memory

    task automatic reset_fifo;

        @(negedge clk);

        rst_n = 0;
        wr_en = 0;
        rd_en = 0;

        discarded_on_reset += model.size();

        model.delete();

        repeat (3) @(negedge clk);
        #1;

        check_status();

        if (overflow !== 1'b0 ||
            underflow !== 1'b0)

            $fatal(1, "RESET ERROR FLAGS FAILED");

        @(negedge clk);

        rst_n = 1;

        reset_events++;

    endtask

    // Move reference and DUT to required occupancy

    task automatic set_occupancy(
        input int target
    );

        while (model.size() < target)
            step(1, 0, DATA_WIDTH'(next_random()));

        while (model.size() > target)
            step(0, 1, '0);

    endtask

    initial begin

        int unsigned random_word;

        reset_fifo();

        // Directed full and empty tests

        for (int i = 0; i < DEPTH; i++)
            step(1, 0, DATA_WIDTH'(i));

        // Reject writes while full

        repeat (4)
            step(1, 0, '1);

        // Full FIFO simultaneous read/write

        repeat (DEPTH*4)
            step(1, 1, DATA_WIDTH'(next_random()));

        // Drain FIFO

        set_occupancy(0);

        // Reject reads while empty

        repeat (4)
            step(0, 1, '0);

        // Empty read/write: no bypass

        step(1, 1, DATA_WIDTH'('hA5));

        step(0, 1, '0);

        // Exhaustive occupancy/request cross

        for (int level = 0;
             level <= DEPTH;
             level++) begin

            for (int operation = 0;
                 operation < 4;
                 operation++) begin

                set_occupancy(level);

                step(
                    1'(operation >> 1),
                    1'(operation),
                    DATA_WIDTH'(next_random())
                );

            end

        end

        // Reset while data is stored

        set_occupancy(DEPTH);

        reset_fifo();

        step(1, 0, '1);

        step(0, 1, '0);

        // Reproducible randomized regression

        for (int i = 0;
             i < RANDOM_CYCLES;
             i++) begin

            random_word = next_random();

            step(
                random_word[0],
                random_word[1],
                DATA_WIDTH'(next_random())
            );

            random_checked++;

        end

        // Final drain and accounting

        set_occupancy(0);

        step(0, 0, '0);

        if (accepted_writes !=
            accepted_reads + discarded_on_reset)

            $fatal(1,
                "FIFO TRANSACTION ACCOUNTING FAILED");

        if ($countones(occupancy_mask) != DEPTH+1 ||
            $countones(request_mask) != 4 ||
            $countones(cross_mask) != (DEPTH+1)*4 ||
            random_checked != RANDOM_CYCLES ||
            overflow_events == 0 ||
            underflow_events == 0 ||
            simultaneous_events == 0 ||
            full_replace_events == 0 ||
            empty_rw_events == 0 ||
            model.size() != 0)

            $fatal(1,
                "FIFO VERIFICATION TARGET FAILED: DEPTH=%0d",
                DEPTH);

        $display("====================================");

        $display("FIFO WIDTH=%0d DEPTH=%0d",
                 DATA_WIDTH, DEPTH);

        $display("Checked cycles: %0d",
                 checked_cycles);

        $display("Random checks: %0d / %0d",
                 random_checked, RANDOM_CYCLES);

        $display("Accepted writes: %0d",
                 accepted_writes);

        $display("Accepted reads: %0d",
                 accepted_reads);

        $display("Discarded on reset: %0d",
                 discarded_on_reset);

        $display("Overflow events: %0d",
                 overflow_events);

        $display("Underflow events: %0d",
                 underflow_events);

        $display("Simultaneous operations: %0d",
                 simultaneous_events);

        $display("Full consume/refill: %0d",
                 full_replace_events);

        $display("Empty read/write: %0d",
                 empty_rw_events);

        $display("Reset events: %0d",
                 reset_events);

        $display("Occupancy bins: %0d / %0d",
                 $countones(occupancy_mask),
                 DEPTH+1);

        $display("Occupancy-operation cross: %0d / %0d",
                 $countones(cross_mask),
                 (DEPTH+1)*4);

        $display("Functional coverage: %0.2f%%",
                 fifo_cov.get_inst_coverage());

        $display("FIFO WIDTH=%0d DEPTH=%0d: PASS",
                 DATA_WIDTH, DEPTH);

        $display(
    "A11 checker discrepancies: %0d",
    unknown_discrepancies
);

done = 1;

    end

endmodule


// Multi-configuration regression top

module uart_sync_fifo_trace_tb;

    wire [5:0] done;

    fifo_trace_case #(
        .DATA_WIDTH(8),
        .DEPTH(2)
    ) case_d2 (.done(done[0]));

    fifo_trace_case #(
        .DATA_WIDTH(8),
        .DEPTH(3)
    ) case_d3 (.done(done[1]));

    fifo_trace_case #(
        .DATA_WIDTH(8),
        .DEPTH(8)
    ) case_d8 (.done(done[2]));

    fifo_trace_case #(
        .DATA_WIDTH(8),
        .DEPTH(16)
    ) case_d16 (.done(done[3]));

    fifo_trace_case #(
        .DATA_WIDTH(8),
        .DEPTH(32)
    ) case_d32 (.done(done[4]));

    fifo_trace_case #(
        .DATA_WIDTH(16),
        .DEPTH(5)
    ) case_w16_d5 (.done(done[5]));

    initial begin

        $display("====================================");
        $display("INDUSTRIAL FIFO VERIFICATION");
        $display("====================================");

        wait (&done);

        $display("====================================");
        $display("FIFO FINAL REGRESSION SUMMARY");
        $display("====================================");

        $display("Verified configurations: 6 / 6");

        $display("Random verification cycles: 60000 / 60000");

        $display("ALL FIFO CONFIGURATIONS: PASS");

        $finish;

    end

    initial begin

        #10_000_000;

        $fatal(1, "FIFO REGRESSION TIMEOUT");

    end

endmodule


