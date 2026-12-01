`timescale 1ns / 1ps

module fifo_toggle_case #(

    parameter int DATA_WIDTH = 8,
    parameter int DEPTH = 16,

    parameter int AF = DEPTH - 1,
    parameter int AE = 1,

    localparam int PW = $clog2(DEPTH),
    localparam int CW = $clog2(DEPTH+1),

    localparam int N = DATA_WIDTH*DEPTH + 2*PW + 2

)(
    output logic done = 0
);

    logic clk = 0;
    logic rst_n = 0;

    always #5 clk = ~clk;

    logic [DATA_WIDTH-1:0] wr_data = '0;
    logic [DATA_WIDTH-1:0] rd_data;

    logic wr_en = 0;
    logic rd_en = 0;

    logic wr_ready, rd_valid;
    logic full, empty;
    logic almost_full, almost_empty;
    logic overflow, underflow;

    logic [CW-1:0] count;

    uart_sync_fifo #(
        .DATA_WIDTH(DATA_WIDTH),
        .DEPTH(DEPTH),
        .ALMOST_FULL_LEVEL(AF),
        .ALMOST_EMPTY_LEVEL(AE)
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

    // Observe actual internal RTL signals.

    wire [N-1:0] observed;

    assign observed[0] = dut.wr_fire;
    assign observed[1] = dut.rd_fire;

    assign observed[2 +: PW] = dut.wr_ptr;

    assign observed[2+PW +: PW] = dut.rd_ptr;

    generate
        for (genvar i = 0; i < DEPTH; i++) begin : g_mem

            assign observed[
                2+2*PW+i*DATA_WIDTH +: DATA_WIDTH
            ] = dut.mem[i];

        end
    endgenerate

    logic [N-1:0] previous = 'x;

    bit [N-1:0] rise_seen = '0;
    bit [N-1:0] fall_seen = '0;

    int checked_writes = 0;
    int checked_reads = 0;
    int threshold_checks = 0;

    // Independent four-state transition monitor.
    // X-to-known transitions do not count.

    always @(posedge clk) begin

        if (rst_n && !done) begin

            for (int i = 0; i < N; i++) begin

                if (previous[i] === 1'b0 &&
                    observed[i] === 1'b1)

                    rise_seen[i] = 1'b1;

                if (previous[i] === 1'b1 &&
                    observed[i] === 1'b0)

                    fall_seen[i] = 1'b1;

            end

            previous = observed;

            if ((^{dut.wr_ptr, dut.rd_ptr,
                   dut.wr_fire, dut.rd_fire,
                   count, rd_data}) === 1'bx)

                $fatal(1, "UNKNOWN FIFO CONTROL OR OUTPUT");

        end
        else begin

            previous = 'x;

        end

    end

    task automatic check_thresholds(input int expected);

        if (count !== CW'(expected) ||
            almost_full !== (expected >= AF) ||
            almost_empty !== (expected <= AE) ||
            full !== (expected == DEPTH) ||
            empty !== (expected == 0))

            $fatal(1,
                "THRESHOLD MISMATCH: WIDTH=%0d DEPTH=%0d COUNT=%0d",
                DATA_WIDTH, DEPTH, expected);

        threshold_checks++;

    endtask

    task automatic fill_and_drain(
        input logic [DATA_WIDTH-1:0] value
    );

        // Fill every memory location.

        for (int i = 0; i < DEPTH; i++) begin

            @(negedge clk);

            wr_en = 1;
            rd_en = 0;
            wr_data = value;

            #1;

            if (wr_ready !== 1'b1)
                $fatal(1, "WRITE NOT ACCEPTED");

            @(posedge clk);
            #1;

            check_thresholds(i+1);

            if (overflow !== 1'b0 ||
                underflow !== 1'b0)
                $fatal(1, "UNEXPECTED FIFO ERROR");

            checked_writes++;

        end

        // Read every memory location.

        for (int i = 0; i < DEPTH; i++) begin

            @(negedge clk);

            wr_en = 0;
            rd_en = 1;

            #1;

            if (rd_valid !== 1'b1 ||
                rd_data !== value)

                $fatal(1,
                    "FIFO READ MISMATCH: DEPTH=%0d EXPECTED=%h ACTUAL=%h",
                    DEPTH, value, rd_data);

            @(posedge clk);
            #1;

            check_thresholds(DEPTH-i-1);

            if (overflow !== 1'b0 ||
                underflow !== 1'b0)
                $fatal(1, "UNEXPECTED FIFO ERROR");

            checked_reads++;

        end

        @(negedge clk);

        wr_en = 0;
        rd_en = 0;

        repeat (2) @(posedge clk);
        #1;

        check_thresholds(0);

    endtask

    initial begin

        repeat (4) @(negedge clk);

        rst_n = 1;

        #1;

        check_thresholds(0);

        // Initialize through legal transactions.
        // Exercise both transition directions.

        fill_and_drain('0);

        fill_and_drain('1);

        fill_and_drain('0);

        // Final independent toggle audit.

        if (rise_seen !== {N{1'b1}} ||
            fall_seen !== {N{1'b1}})

            $fatal(1,
                "TOGGLE AUDIT FAILED: WIDTH=%0d DEPTH=%0d RISE=%h FALL=%h",
                DATA_WIDTH, DEPTH,
                rise_seen, fall_seen);

        $display("====================================");

        $display(
            "FIFO TOGGLE AUDIT WIDTH=%0d DEPTH=%0d AF=%0d AE=%0d",
            DATA_WIDTH, DEPTH, AF, AE);

        $display("Verified writes: %0d", checked_writes);

        $display("Verified reads: %0d", checked_reads);

        $display("Threshold checks: %0d", threshold_checks);

        $display("Write pointer rise: %b",
                 rise_seen[2 +: PW]);

        $display("Write pointer fall: %b",
                 fall_seen[2 +: PW]);

        $display("Write fire rise/fall: %b/%b",
                 rise_seen[0], fall_seen[0]);

        $display("Rising transitions: %0d / %0d",
                 $countones(rise_seen), N);

        $display("Falling transitions: %0d / %0d",
                 $countones(fall_seen), N);

        $display("Independent toggle audit: PASS");

        done = 1;

    end

endmodule


module uart_sync_fifo_toggle_tb;

    wire [7:0] done;

    fifo_toggle_case #(
        .DATA_WIDTH(8), .DEPTH(2)
    ) case_d2 (.done(done[0]));

    fifo_toggle_case #(
        .DATA_WIDTH(8), .DEPTH(3)
    ) case_d3 (.done(done[1]));

    fifo_toggle_case #(
        .DATA_WIDTH(8), .DEPTH(8)
    ) case_d8 (.done(done[2]));

    fifo_toggle_case #(
        .DATA_WIDTH(8), .DEPTH(16)
    ) case_d16 (.done(done[3]));

    fifo_toggle_case #(
        .DATA_WIDTH(8), .DEPTH(32)
    ) case_d32 (.done(done[4]));

    fifo_toggle_case #(
        .DATA_WIDTH(16), .DEPTH(5)
    ) case_w16_d5 (.done(done[5]));

    // Custom threshold boundary configurations.

    fifo_toggle_case #(
        .DATA_WIDTH(8), .DEPTH(16),
        .AF(16), .AE(0)
    ) case_custom1 (.done(done[6]));

    fifo_toggle_case #(
        .DATA_WIDTH(16), .DEPTH(5),
        .AF(1), .AE(4)
    ) case_custom2 (.done(done[7]));

    initial begin

        $display("FIFO INDEPENDENT TOGGLE AUDIT");

        wait (&done);

        $display("====================================");
        $display("FIFO TOGGLE FINAL SUMMARY");
        $display("Verified configurations: 8 / 8");
        $display("Custom threshold cases: 2 / 2");
        $display("ALL FIFO TOGGLE AUDITS: PASS");
        $display("====================================");

        $finish;

    end

    initial begin

        #100000;

        $fatal(1, "FIFO TOGGLE AUDIT TIMEOUT");

    end

endmodule
