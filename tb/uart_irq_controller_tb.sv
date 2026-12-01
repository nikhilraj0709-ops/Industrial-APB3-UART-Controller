`timescale 1ns / 1ps

module uart_irq_controller_tb;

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

    initial begin

        logic [10:0] one;
        logic [10:0] pattern;

        $display("UART IRQ DIRECTED REGRESSION");

        reset_controller();

        // Phase 1: Individual interrupt sources.

        for (int i = 0; i < 11; i++) begin

            one = 11'b1 << i;

            reset_controller();

            // Source active while masked.

            step(one,0,0,0,0);

            if (irq_status !== one || irq !== 0)

                $fatal(1,"SOURCE MAPPING ERROR");

            source_seen[i] = 1;

            // Enable corresponding interrupt.

            step(one,1,one,0,0);

            if (irq_pending !== one || irq !== 1)

                $fatal(1,"INTERRUPT ENABLE FAILED");

            // Disable again without clearing status.

            step(one,1,0,0,0);

            if (irq_status !== one || irq !== 0)

                $fatal(1,"INTERRUPT MASKING FAILED");

            mask_seen[i] = 1;

            // Re-enable and remove source.

            step(one,1,one,0,0);
            step(0,0,0,0,0);

            if (is_event(i)) begin

                if (irq_status !== one || irq !== 1)

                    $fatal(1,"STICKY RETENTION FAILED");

                sticky_seen[i] = 1;

                // Clear a different event bit first.

                step(0,0,0,1,~one);

                if (irq_status !== one)

                    $fatal(1,"SELECTIVE CLEAR FAILED");

                // Clear the actual pending event.

                step(0,0,0,1,one);

                if (irq_status !== 0 || irq !== 0)

                    $fatal(1,"W1C FAILED");

                clear_seen[i] = 1;

                // Simultaneous hardware set and W1C.

                step(one,0,0,1,one);

                if (irq_status !== one || irq !== 1)

                    $fatal(1,"HARDWARE PRIORITY FAILED");

                priority_seen[i] = 1;

                step(0,0,0,1,one);

            end else begin

                if (irq_status !== 0 || irq !== 0)

                    $fatal(1,"LEVEL RELEASE FAILED");

                step(one,0,0,1,11'h7FF);

                if (irq_status !== one || irq !== 1)

                    $fatal(1,"W1C CLEARED LEVEL SOURCE");

                step(0,0,0,0,0);

                level_seen[i] = 1;

            end

            $display("INTERRUPT SOURCE %0d PASS",i);

        end

        // Phase 2: Exhaustive source combinations.

        reset_controller();

        step(0,1,11'h7FF,0,0);

        for (int i = 0; i < 2048; i++) begin

            pattern = 11'(i);

            step(0,0,0,1,11'h7FF);

            step(pattern,0,0,0,0);

            if (irq_status !== pattern ||
                irq_pending !== pattern)

                $fatal(1,"SOURCE COMBINATION FAILED");

            combinations_seen[i] = 1;

            step(0,0,0,0,0);

            if (irq_status !== event_only(pattern))

                $fatal(1,"COMBINATION RETENTION FAILED");

        end

        $display("EXHAUSTIVE SOURCE COMBINATIONS PASS");

        // Phase 3: Exhaustive enable masks.

        reset_controller();

        step(11'h7FF,1,0,0,0);

        for (int i = 0; i < 2048; i++) begin

            pattern = 11'(i);

            step(11'h7FF,1,pattern,0,0);

            if (irq_pending !== pattern ||
                irq_status !== 11'h7FF)

                $fatal(1,"ENABLE COMBINATION FAILED");

            enables_seen[i] = 1;

        end

        $display("EXHAUSTIVE ENABLE MASKS PASS");

        // Phase 4: Selective clearing of simultaneous
        // events while preserving other pending bits.

        step(0,1,11'h7FF,0,0);

        for (int i = 0; i < 11; i++) begin

            if (is_event(i)) begin

                one = 11'b1 << i;

                step(0,0,0,1,one);

                if (irq_status[i] !== 0)

                    $fatal(1,"MULTI-EVENT CLEAR FAILED");

            end

        end

        if (irq_status !== 0 || irq !== 0)

            $fatal(1,"MULTI-EVENT DRAIN FAILED");

        $display("MULTIPLE STICKY EVENT CLEAR PASS");

        // Phase 5: Reset while interrupts pending.

        step(11'h7FF,1,11'h7FF,0,0);

        if (irq !== 1)

            $fatal(1,"RESET PRECONDITION FAILED");

        step(11'h7FF,1,11'h7FF,1,11'h7FF,0);

        step(0,0,0,0,0,0);

        step(0,0,0,0,0,1);

        if (irq_enable !== 0 ||
            irq_status !== 0 ||
            irq_pending !== 0 ||
            irq !== 0)

            $fatal(1,"RESET RECOVERY FAILED");

        // Confirm post-reset interrupt operation.

        step(11'h004,1,11'h004,0,0);
        step(0,0,0,0,0);
        step(0,0,0,1,11'h004);

        $display("RESET AND RECOVERY PASS");

        // Verify every planned coverage target.

        if (source_seen !== 11'h7FF ||
            mask_seen !== 11'h7FF ||
            level_seen !== 11'h03B ||
            sticky_seen !== 11'h7C4 ||
            clear_seen !== 11'h7C4 ||
            priority_seen !== 11'h7C4 ||
            combinations_seen !== {2048{1'b1}} ||
            enables_seen !== {2048{1'b1}})

            $fatal(1,"IRQ VERIFICATION INCOMPLETE");

        $display("====================================");

        $display("IRQ DIRECTED FINAL SUMMARY");

        $display("Individual sources: %0d / 11",
            $countones(source_seen));

        $display("Individual masking: %0d / 11",
            $countones(mask_seen));

        $display("Level behavior: %0d / 5",
            $countones(level_seen));

        $display("Sticky retention: %0d / 6",
            $countones(sticky_seen));

        $display("Selective W1C: %0d / 6",
            $countones(clear_seen));

        $display("Hardware priority: %0d / 6",
            $countones(priority_seen));

        $display("Source combinations: %0d / 2048",
            $countones(combinations_seen));

        $display("Enable combinations: %0d / 2048",
            $countones(enables_seen));

        $display("Scoreboard checks: %0d",checks);

        $display("Reset and recovery: PASS");

        $display("UART IRQ DIRECTED TESTS: PASS");

        $display("====================================");

        $finish;

    end

    initial begin

        #1000000;

        $fatal(1,"IRQ DIRECTED TIMEOUT");

    end

endmodule

