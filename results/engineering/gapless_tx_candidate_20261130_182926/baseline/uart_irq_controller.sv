`timescale 1ns / 1ps

module uart_irq_controller (

    input  logic clk,
    input  logic rst_n,

    // Level-sensitive interrupt sources.

    input  logic tx_fifo_empty,
    input  logic tx_fifo_almost_empty,

    input  logic rx_data_available,
    input  logic rx_fifo_almost_full,
    input  logic rx_fifo_full,

    // Event-sensitive interrupt sources.

    input  logic tx_done,

    input  logic parity_error,
    input  logic framing_error,
    input  logic overrun_error,
    input  logic false_start,
    input  logic fifo_internal_error,

    // Software register controls.

    input  logic        irq_enable_wr,
    input  logic [10:0] irq_enable_wdata,

    input  logic        irq_clear_wr,
    input  logic [10:0] irq_clear_wdata,

    // Interrupt register outputs.

    output logic [10:0] irq_enable,
    output logic [10:0] irq_status,
    output logic [10:0] irq_pending,

    output logic irq

);

    // Interrupt register bit assignments.
    //
    // Bit  0 : TX FIFO empty
    // Bit  1 : TX FIFO almost empty
    // Bit  2 : TX transmission complete
    // Bit  3 : RX data available
    // Bit  4 : RX FIFO almost full
    // Bit  5 : RX FIFO full
    // Bit  6 : Parity error
    // Bit  7 : Framing error
    // Bit  8 : Overrun error
    // Bit  9 : False start
    // Bit 10 : Internal FIFO error

    localparam logic [10:0] EVENT_MASK = 11'h7C4;

    localparam logic [10:0] LEVEL_MASK = 11'h03B;

    logic [10:0] level_sources;
    logic [10:0] event_sources;

    logic [10:0] sticky_events;
    logic [10:0] clear_mask;

    // Level interrupt mapping.

    assign level_sources = {

        5'b00000,

        rx_fifo_full,
        rx_fifo_almost_full,
        rx_data_available,

        1'b0,

        tx_fifo_almost_empty,
        tx_fifo_empty

    };

    // Event interrupt mapping.

    assign event_sources = {

        fifo_internal_error,
        false_start,
        overrun_error,
        framing_error,
        parity_error,

        3'b000,

        tx_done,

        2'b00

    };

    // Software can clear sticky events only.
    // W1C writes cannot clear active level sources.

    assign clear_mask = irq_clear_wr
                      ? (irq_clear_wdata & EVENT_MASK)
                      : 11'b0;

    // Interrupt enable register.

    always_ff @(posedge clk) begin

        if (!rst_n)

            irq_enable <= '0;

        else if (irq_enable_wr)

            irq_enable <= irq_enable_wdata;

    end

    // Sticky event capture.
    //
    // Hardware event capture is independent
    // of the interrupt enable mask.
    //
    // Hardware set has priority over
    // simultaneous software clear.

    always_ff @(posedge clk) begin

        if (!rst_n)

            sticky_events <= '0;

        else

            sticky_events <=

                ((sticky_events & ~clear_mask)
                 | event_sources) & EVENT_MASK;

    end

    // Raw status and masked pending interrupts.

    assign irq_status =

        (level_sources & LEVEL_MASK)
        | sticky_events;

    assign irq_pending = irq_status & irq_enable;

    // Suppress IRQ during reset.

    assign irq = rst_n && (|irq_pending);

endmodule

