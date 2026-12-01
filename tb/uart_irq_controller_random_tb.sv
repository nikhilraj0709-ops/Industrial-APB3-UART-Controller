`timescale 1ns / 1ps

module uart_irq_controller_random_tb;

    logic clk = 0;
    logic rst_n = 0;

    always #5 clk = ~clk;

    logic [10:0] sources = 0;

    logic irq_enable_wr = 0;
    logic [10:0] irq_enable_wdata = 0;

    logic irq_clear_wr = 0;
    logic [10:0] irq_clear_wdata = 0;

    wire [10:0] irq_enable;
    wire [10:0] irq_status;
    wire [10:0] irq_pending;

    wire irq;

    uart_irq_controller dut (

        .clk(clk),
        .rst_n(rst_n),

        .tx_fifo_empty(sources[0]),
        .tx_fifo_almost_empty(sources[1]),

        .tx_done(sources[2]),

        .rx_data_available(sources[3]),
        .rx_fifo_almost_full(sources[4]),
        .rx_fifo_full(sources[5]),

        .parity_error(sources[6]),
        .framing_error(sources[7]),
        .overrun_error(sources[8]),
        .false_start(sources[9]),
        .fifo_internal_error(sources[10]),

        .irq_enable_wr(irq_enable_wr),
        .irq_enable_wdata(irq_enable_wdata),

        .irq_clear_wr(irq_clear_wr),
        .irq_clear_wdata(irq_clear_wdata),

        .irq_enable(irq_enable),
        .irq_status(irq_status),
        .irq_pending(irq_pending),

        .irq(irq)

    );

    // Independent reference scoreboard.

    logic [10:0] model_enable = 0;
    logic [10:0] model_sticky = 0;

    logic [10:0] expected_status;
    logic [10:0] expected_pending;

    bit [10:0] source_seen = 0;
    bit [10:0] mask_seen = 0;
    bit [10:0] level_seen = 0;
    bit [10:0] sticky_seen = 0;
    bit [10:0] clear_seen = 0;
    bit [10:0] priority_seen = 0;

    bit [2047:0] combinations_seen = 0;
    bit [2047:0] enables_seen = 0;

    int checks = 0;

    // Independent classification of event bits.

    function automatic bit is_event(input int n);

        case (n)

            2,6,7,8,9,10: return 1;

            default: return 0;

        endcase

    endfunction

    function automatic logic [10:0] event_only(
        input logic [10:0] value
    );

        logic [10:0] result;

        result = 0;

        for (int k = 0; k < 11; k++)

            if (is_event(k))
                result[k] = value[k];

        return result;

    endfunction

    // Eight positive assertions.

    A01_PENDING:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        irq_pending == (irq_status & irq_enable)
    )
    else $error("A01: Incorrect pending mask");

    A02_IRQ:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        irq == (|irq_pending)
    )
    else $error("A02: Incorrect IRQ output");

    A03_DISABLED:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        irq_enable == 0 |-> !irq
    )
    else $error("A03: Disabled interrupt asserted");

    A04_ENABLE_WRITE:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        irq_enable_wr
        |=> irq_enable == $past(irq_enable_wdata)
    )
    else $error("A04: Enable write failed");

    A05_ENABLE_HOLD:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        !irq_enable_wr |=> $stable(irq_enable)
    )
    else $error("A05: Enable changed without write");

    A06_LEVEL_STATUS:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        (irq_status & 11'h03B) ==
        (sources & 11'h03B)
    )
    else $error("A06: Incorrect level status");

    A07_RESET:
    assert property (
        @(posedge clk)
        !rst_n |=>
        (irq_enable == 0 &&
         (irq_status & 11'h7C4) == 0)
    )
    else $error("A07: Reset failed");

    A08_KNOWN:
    assert property (
        @(posedge clk) disable iff (!rst_n)
        !$isunknown({
            irq_enable,
            irq_status,
            irq_pending,
            irq
        })
    )
    else $error("A08: Unknown interrupt output");

    // Drive inputs at the falling edge.
    // Update reference model at the rising edge.
    // Compare after sequential state updates.

    task automatic step(

        input logic [10:0] src,

        input bit en_wr,
        input logic [10:0] en_data,

        input bit clr_wr,
        input logic [10:0] clr_data,

        input bit reset_n = 1

    );

        @(negedge clk);

        rst_n = reset_n;

        sources = src;

        irq_enable_wr = en_wr;
        irq_enable_wdata = en_data;

        irq_clear_wr = clr_wr;
        irq_clear_wdata = clr_data;

        @(posedge clk);

        if (!reset_n) begin

            model_enable = 0;
            model_sticky = 0;

        end else begin

            if (en_wr)
                model_enable = en_data;

            for (int k = 0; k < 11; k++) begin

                if (is_event(k)) begin

                    if (src[k])
                        model_sticky[k] = 1;

                    else if (clr_wr && clr_data[k])
                        model_sticky[k] = 0;

                end

            end

        end

        expected_status = 0;

        for (int k = 0; k < 11; k++) begin

            if (is_event(k))
                expected_status[k] = model_sticky[k];

            else
                expected_status[k] = src[k];

        end

        expected_pending =
            expected_status & model_enable;

        #1;

        if (irq_enable !== model_enable ||
            irq_status !== expected_status ||
            irq_pending !== expected_pending ||
            irq !== (reset_n && (|expected_pending)))

            $fatal(1,

                "IRQ SCOREBOARD FAILURE T=%0t SRC=%h ENABLE=%h STATUS=%h EXPECTED=%h PENDING=%h EXPECTED_PENDING=%h",

                $time,src,irq_enable,
                irq_status,expected_status,
                irq_pending,expected_pending

            );

        checks++;

    endtask

    task automatic reset_controller;

        step(0,0,0,0,0,0);
        step(0,0,0,0,0,0);

        step(0,0,0,0,0,1);

    endtask


    localparam int RANDOM_CYCLES = 10000;

    int unsigned rng = 32'h12AC79E5;

    int random_checks = 0;
    int reset_checks = 0;

    int enable_writes = 0;
    int clear_writes = 0;
    int simultaneous_writes = 0;

    int hardware_priority_checks = 0;

    bit [7:0] control_seen = 0;
    bit [47:0] arbitration_seen = 0;

    // Independent output transition audit.

    localparam int N = 34;

    wire [N-1:0] observed = {
        irq_enable,
        irq_status,
        irq_pending,
        irq
    };

    logic [N-1:0] previous = 'x;

    bit [N-1:0] rise_seen = 0;
    bit [N-1:0] fall_seen = 0;

    function automatic int unsigned next_random();

        rng = rng ^ (rng << 13);
        rng = rng ^ (rng >> 17);
        rng = rng ^ (rng << 5);

        return rng;

    endfunction

    // Control operation scenario coverage.

    covergroup control_cg
        with function sample(
            bit en,
            bit clr,
            bit evt
        );

        option.per_instance = 1;

        enable_write: coverpoint en;
        clear_write: coverpoint clr;
        event_active: coverpoint evt;

        operation_cross: cross
            enable_write,
            clear_write,
            event_active;

    endgroup

    control_cg control_cov = new();

    // Six sticky event sources.
    // Each source has eight arbitration combinations:
    // previous pending x hardware event x W1C.

    covergroup arbitration_cg
        with function sample(
            int source_id,
            bit old_pending,
            bit hardware_set,
            bit software_clear
        );

        option.per_instance = 1;

        event_id: coverpoint source_id {
            bins events[] = {[0:5]};
        }

        old_state: coverpoint old_pending;
        hw_set: coverpoint hardware_set;
        sw_clear: coverpoint software_clear;

        arbitration_cross: cross
            event_id,
            old_state,
            hw_set,
            sw_clear;

    endgroup

    arbitration_cg arbitration_cov = new();

    task automatic audit_transitions;

        if ($isunknown(observed))
            $fatal(1,"UNKNOWN INTERRUPT OUTPUT");

        for (int k = 0; k < N; k++) begin

            if (previous[k] === 1'b0 &&
                observed[k] === 1'b1)

                rise_seen[k] = 1;

            if (previous[k] === 1'b1 &&
                observed[k] === 1'b0)

                fall_seen[k] = 1;

        end

        previous = observed;

    endtask

    initial begin

        int unsigned random_word;

        logic [10:0] src;
        logic [10:0] en_data;
        logic [10:0] clr_data;

        logic [10:0] old_sticky;

        bit en_wr;
        bit clr_wr;
        bit reset_n;
        bit event_active;
        bit effective_clear;

        int event_index;
        int cross_index;
        int control_index;

        $display("UART IRQ RANDOMIZED REGRESSION");
        $display("RANDOM SEED: 12AC79E5");

        reset_controller();

        previous = observed;

        for (int i = 0; i < RANDOM_CYCLES; i++) begin

            // Generate random values separately
            // before passing them to the scoreboard.

            random_word = next_random();
            src = random_word[10:0];

            random_word = next_random();
            en_data = random_word[10:0];

            random_word = next_random();
            clr_data = random_word[10:0];

            random_word = next_random();

            en_wr = random_word[0];
            clr_wr = random_word[1];

            reset_n =
                (random_word[7:2] != 6'b000000);

            // Regular idle-source cycles ensure
            // event-inactive scenarios are exercised.

            if ((i % 8) == 0)
                src = 0;

            // Guaranteed intermittent resets.

            if ((i % 257) == 0)
                reset_n = 0;

            old_sticky = model_sticky;

            step(
                src,
                en_wr,
                en_data,
                clr_wr,
                clr_data,
                reset_n
            );

            random_checks++;

            if (!reset_n) begin

                reset_checks++;

                // Do not count transitions
                // across reset boundaries.

                previous = 'x;

                if (irq !== 0 ||
                    irq_enable !== 0 ||
                    (irq_status & 11'h7C4) !== 0)

                    $fatal(1,"RANDOM RESET FAILURE");

            end else begin

                audit_transitions();

                if (en_wr)
                    enable_writes++;

                if (clr_wr)
                    clear_writes++;

                if (en_wr && clr_wr)
                    simultaneous_writes++;

                event_active = |event_only(src);

                control_cov.sample(
                    en_wr,
                    clr_wr,
                    event_active
                );

                control_index =
                    int'(en_wr)*4 +
                    int'(clr_wr)*2 +
                    int'(event_active);

                control_seen[control_index] = 1;

                event_index = 0;

                for (int k = 0; k < 11; k++) begin

                    if (is_event(k)) begin

                        effective_clear =
                            clr_wr && clr_data[k];

                        arbitration_cov.sample(
                            event_index,
                            old_sticky[k],
                            src[k],
                            effective_clear
                        );

                        cross_index =
                            event_index*8 +
                            int'(old_sticky[k])*4 +
                            int'(src[k])*2 +
                            int'(effective_clear);

                        arbitration_seen[cross_index] = 1;

                        if (src[k] && effective_clear) begin

                            if (irq_status[k] !== 1)

                                $fatal(1,
                                    "HARDWARE PRIORITY FAILURE");

                            hardware_priority_checks++;

                        end

                        event_index++;

                    end

                end

            end

            if ((i+1)%1000 == 0)

                $display(
                    "RANDOM CYCLES VERIFIED: %0d / %0d",
                    i+1,RANDOM_CYCLES
                );

        end

        // Final drain of all pending interrupts.

        step(0,1,0,1,11'h7FF);

        audit_transitions();

        if (irq_enable !== 0 ||
            irq_status !== 0 ||
            irq_pending !== 0 ||
            irq !== 0)

            $fatal(1,"FINAL INTERRUPT DRAIN FAILED");

        if (random_checks != RANDOM_CYCLES ||
            reset_checks == 0 ||
            enable_writes == 0 ||
            clear_writes == 0 ||
            simultaneous_writes == 0 ||
            hardware_priority_checks == 0)

            $fatal(1,"RANDOM ACCOUNTING FAILED");

        if (control_seen !== 8'hFF ||
            arbitration_seen !== {48{1'b1}})

            $fatal(1,"FUNCTIONAL CROSS INCOMPLETE");

        if (control_cov.get_inst_coverage() < 99.999 ||
            arbitration_cov.get_inst_coverage() < 99.999)

            $fatal(1,"COVERGROUP INCOMPLETE");

        $display("====================================");

        $display("IRQ RANDOM FINAL SUMMARY");

        $display("Random cycles: %0d / 10000",
            random_checks);

        $display("Random reset checks: %0d",
            reset_checks);

        $display("Enable writes: %0d",
            enable_writes);

        $display("W1C writes: %0d",
            clear_writes);

        $display("Simultaneous writes: %0d",
            simultaneous_writes);

        $display("Hardware priority checks: %0d",
            hardware_priority_checks);

        $display("Control cross bins: %0d / 8",
            $countones(control_seen));

        $display("Arbitration cross bins: %0d / 48",
            $countones(arbitration_seen));

        $display("Control functional coverage: %0.2f%%",
            control_cov.get_inst_coverage());

        $display("Arbitration functional coverage: %0.2f%%",
            arbitration_cov.get_inst_coverage());

        $display("Rising mask: %h",rise_seen);
        $display("Falling mask: %h",fall_seen);

        $display("Rising transitions: %0d / 34",
            $countones(rise_seen));

        $display("Falling transitions: %0d / 34",
            $countones(fall_seen));

        $display("Total targeted transitions: %0d / 68",
            $countones(rise_seen)+
            $countones(fall_seen));

        $display("Scoreboard checks: %0d",checks);

        if (rise_seen !== {N{1'b1}} ||
            fall_seen !== {N{1'b1}})

            $fatal(1,"TARGET TOGGLE COVERAGE INCOMPLETE");

        $display("FINAL INTERRUPT DRAIN: PASS");

        $display("UART IRQ RANDOM TESTS: PASS");

        $display("====================================");

        $finish;

    end

    initial begin

        #1000000;

        $fatal(1,"IRQ RANDOM TIMEOUT");

    end

endmodule

