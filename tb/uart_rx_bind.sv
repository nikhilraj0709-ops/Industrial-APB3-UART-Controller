`timescale 1ns / 1ps

bind uart_rx uart_rx_assertions rx_sva_checker (
    .clk(clk),
    .rst_n(rst_n),
    .rx_data(rx_data),
    .rx_valid(rx_valid),
    .rx_ready(rx_ready),
    .rx_busy(rx_busy),
    .framing_error(framing_error),
    .overrun_error(overrun_error),
    .false_start(false_start)
);
