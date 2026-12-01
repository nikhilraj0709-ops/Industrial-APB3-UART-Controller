`timescale 1ns / 1ps

module uart_tx_assertions (
    input logic clk,
    input logic rst_n,
    input logic baud_tick,
    input logic tx_valid,
    input logic tx_ready,
    input logic tx_serial,
    input logic tx_busy,
    input logic tx_done
);

    int assertion_failures = 0;

    // Idle serial line must remain high
    ap_idle_high:
    assert property (
        @(posedge clk)
        disable iff (!rst_n)
        !tx_busy |-> tx_serial
    )
    else begin
        assertion_failures++;
        $error("SVA: Idle line not high");
    end

    // Ready and busy must not overlap
    ap_ready_busy:
    assert property (
        @(posedge clk)
        disable iff (!rst_n)
        !(tx_ready && tx_busy)
    )
    else begin
        assertion_failures++;
        $error("SVA: Ready and busy overlap");
    end

    // Accepted request must activate busy
    ap_handshake:
    assert property (
        @(posedge clk)
        disable iff (!rst_n)
        (tx_valid && tx_ready) |=> tx_busy
    )
    else begin
        assertion_failures++;
        $error("SVA: Handshake failure");
    end

    // Completion must be a single-cycle pulse
    ap_done_pulse:
    assert property (
        @(posedge clk)
        disable iff (!rst_n)
        tx_done |=> !tx_done
    )
    else begin
        assertion_failures++;
        $error("SVA: Done pulse too long");
    end

    // Completed frame must have idle-high output
    ap_done_idle:
    assert property (
        @(posedge clk)
        disable iff (!rst_n)
        tx_done |-> (!tx_busy && tx_serial && tx_ready)
    )
    else begin
        assertion_failures++;
        $error("SVA: Invalid completion state");
    end

    // Serial transitions only at baud boundaries
    ap_serial_timing:
    assert property (
        @(posedge clk)
        disable iff (!rst_n)
        ($past(rst_n) && $changed(tx_serial))
        |-> $past(baud_tick)
    )
    else begin
        assertion_failures++;
        $error("SVA: Serial timing violation");
    end

    // Active-low synchronous reset
    ap_reset:
    assert property (
        @(posedge clk)
        !rst_n |=> (tx_serial && !tx_busy && !tx_done)
    )
    else begin
        assertion_failures++;
        $error("SVA: Reset failure");
    end

    // Assertion coverage
    cp_handshake:
    cover property (
        @(posedge clk)
        disable iff (!rst_n)
        tx_valid && tx_ready
    );

    cp_completion:
    cover property (
        @(posedge clk)
        disable iff (!rst_n)
        tx_done
    );

    cp_reset:
    cover property (
        @(posedge clk)
        !rst_n
    );

endmodule
