`timescale 1ns / 1ps

module uart_full_duplex_prog #(

    parameter int CLK_FREQ_HZ = 100_000_000,
    parameter int BAUD_RATE   = 115_200

)(

    input  logic       clk,
    input  logic       rst_n,


    // Runtime baud configuration

    input  logic        cfg_valid,
    input  logic [31:0] cfg_baud,
    input  logic        cfg_idle,

    output logic        cfg_allowed,
    output logic        cfg_applied,
    output logic        cfg_rejected,
    output logic [31:0] active_baud,

    // TX configuration

    input  logic [1:0] tx_parity_mode,
    input  logic       tx_two_stop_bits,

    // RX configuration

    input  logic [1:0] rx_parity_mode,
    input  logic       rx_two_stop_bits,

    // Parallel TX interface

    input  logic [7:0] tx_data,
    input  logic       tx_valid,
    output logic       tx_ready,

    // Parallel RX interface

    output logic [7:0] rx_data,
    output logic       rx_valid,
    input  logic       rx_ready,

    // Physical UART interface

    output logic       tx_serial,
    input  logic       rx_serial,

    // Status outputs

    output logic       tx_busy,
    output logic       tx_done,
    output logic       rx_busy,

    // RX error events

    output logic       parity_error,
    output logic       framing_error,
    output logic       overrun_error,
    output logic       false_start,

    // Combined status outputs

    output logic       uart_busy,
    output logic rx_error,
    output logic rx_line_sync

);

    logic baud_tick;
    logic os_tick;

    // Shared fractional baud generator

    uart_baud_programmable #(

        .CLK_FREQ_HZ(CLK_FREQ_HZ),
        .RESET_BAUD(BAUD_RATE)

    ) u_baud_gen (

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

    // Independently configurable transmitter

    uart_tx_configurable u_tx (

        .clk(clk),
        .rst_n(rst_n),

        .baud_tick(baud_tick),

        .tx_valid(tx_valid),
        .tx_data(tx_data),

        .parity_mode(tx_parity_mode),
        .two_stop_bits(tx_two_stop_bits),

        .tx_ready(tx_ready),
        .tx_serial(tx_serial),

        .tx_busy(tx_busy),
        .tx_done(tx_done)

    );

    // Independently configurable receiver

    uart_rx_configurable u_rx (

        .clk(clk),
        .rst_n(rst_n),

        .os_tick(os_tick),
        .rx_serial(rx_serial),

        .parity_mode(rx_parity_mode),
        .two_stop_bits(rx_two_stop_bits),

        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_ready(rx_ready),

        .rx_busy(rx_busy),

        .parity_error(parity_error),
        .framing_error(framing_error),
        .overrun_error(overrun_error),
        .false_start(false_start),
        .rx_line_sync(rx_line_sync)

    );

    // Combined activity status

    assign uart_busy = tx_busy | rx_busy;

    // Combined receiver error event

    assign rx_error = parity_error  |
                      framing_error |
                      overrun_error |
                      false_start;

endmodule



