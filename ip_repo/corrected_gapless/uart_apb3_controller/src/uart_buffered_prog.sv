`timescale 1ns / 1ps

module uart_buffered_prog #(

    parameter int CLK_FREQ_HZ = 100_000_000,
    parameter int BAUD_RATE = 115_200,

    parameter int TX_FIFO_DEPTH = 16,
    parameter int RX_FIFO_DEPTH = 16,

    parameter int TX_AF_LEVEL = TX_FIFO_DEPTH-1,
    parameter int TX_AE_LEVEL = 1,

    parameter int RX_AF_LEVEL = RX_FIFO_DEPTH-1,
    parameter int RX_AE_LEVEL = 1,

    localparam int TX_COUNT_WIDTH =
        $clog2(TX_FIFO_DEPTH+1),

    localparam int RX_COUNT_WIDTH =
        $clog2(RX_FIFO_DEPTH+1)

)(

    input logic clk,
    input logic rst_n,


    input  logic        cfg_valid,
    input  logic [31:0] cfg_baud,

    output logic        cfg_idle,
    output logic        cfg_allowed,
    output logic        cfg_applied,
    output logic        cfg_rejected,
    output logic [31:0] active_baud,

    // Host transmit interface

    input  logic [7:0] tx_data,
    input  logic       tx_valid,
    output logic       tx_ready,

    input logic [1:0] tx_parity_mode,
    input logic       tx_two_stop_bits,

    // Host receive interface

    output logic [7:0] rx_data,
    output logic       rx_valid,
    input  logic       rx_ready,

    input logic [1:0] rx_parity_mode,
    input logic       rx_two_stop_bits,

    // Serial interface

    output logic tx_serial,
    input  logic rx_serial,

    // UART activity

    output logic tx_busy,
    output logic tx_done,
    output logic rx_busy,
    output logic uart_busy,

    // RX protocol errors

    output logic parity_error,
    output logic framing_error,
    output logic overrun_error,
    output logic false_start,
    output logic rx_error,

    // TX FIFO status

    output logic tx_fifo_full,
    output logic tx_fifo_empty,
    output logic tx_fifo_almost_full,
    output logic tx_fifo_almost_empty,

    output logic [TX_COUNT_WIDTH-1:0]
        tx_fifo_count,

    // RX FIFO status

    output logic rx_fifo_full,
    output logic rx_fifo_empty,
    output logic rx_fifo_almost_full,
    output logic rx_fifo_almost_empty,

    output logic [RX_COUNT_WIDTH-1:0]
        rx_fifo_count,

    // Additional status

    output logic tx_backpressure,
    output logic rx_pending,

    output logic fifo_internal_error

);


        // Configuration guard uses the receiver's
    // fully synchronized serial input.
    logic rx_line_sync;
    logic rx_idle_history;
    logic [2:0] rx_guard_warmup;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            rx_idle_history <= 1'b0;
            rx_guard_warmup <= 3'b000;
        end
        else begin
            rx_idle_history <= rx_line_sync;
            rx_guard_warmup <= {
                rx_guard_warmup[1:0], 1'b1
            };
        end
    end

    logic core_tx_busy;

    assign cfg_idle =
        rst_n &&
        tx_fifo_empty &&
        !core_tx_busy &&
        !tx_valid &&
        !rx_busy &&
        (rx_guard_warmup[2] &&
         rx_line_sync &&
         rx_idle_history);

    // TX FIFO entry:
    // [10]  : Two stop bits
    // [9:8] : Parity mode
    // [7:0] : Payload

    logic [10:0] tx_fifo_wr_data;
    logic [10:0] tx_fifo_rd_data;

    logic tx_fifo_wr_en;
    logic tx_fifo_wr_ready;

    logic tx_fifo_rd_en;
    logic tx_fifo_rd_valid;

    logic tx_fifo_overflow;
    logic tx_fifo_underflow;

    // RX FIFO internal interface

    logic rx_fifo_wr_en;
    logic rx_fifo_wr_ready;

    logic rx_fifo_rd_en;
    logic rx_fifo_rd_valid;

    logic rx_fifo_overflow;
    logic rx_fifo_underflow;

    // Full-duplex core interface

    logic core_tx_ready;


    logic [7:0] core_rx_data;
    logic core_rx_valid;
    logic core_rx_ready;

    // -------------------------------------
    // TX FIFO handshake
    // -------------------------------------

    assign tx_fifo_wr_data = {
        tx_two_stop_bits,
        tx_parity_mode,
        tx_data
    };

    assign tx_ready =
        rst_n && tx_fifo_wr_ready;

    assign tx_fifo_wr_en =
        tx_valid && tx_ready;

    assign tx_fifo_rd_en =
        rst_n &&
        tx_fifo_rd_valid &&
        core_tx_ready;

    assign tx_backpressure =
        rst_n && tx_valid && !tx_ready;

    // -------------------------------------
    // RX FIFO handshake
    // -------------------------------------

    assign core_rx_ready =
        rst_n && rx_fifo_wr_ready;

    assign rx_fifo_wr_en =
        core_rx_valid && core_rx_ready;

    assign rx_valid =
        rst_n && rx_fifo_rd_valid;

    assign rx_fifo_rd_en =
        rx_valid && rx_ready;

    assign rx_pending = core_rx_valid;

    // -------------------------------------
    // Combined activity and error status
    // -------------------------------------

    // TX remains busy while a frame is active
    // or queued data is waiting.

    assign tx_busy =
        core_tx_busy || !tx_fifo_empty;

    assign uart_busy =
        tx_busy || rx_busy;

    // FIFO rejection flags should never assert
    // during valid ready/valid operation.

    assign fifo_internal_error =
        tx_fifo_overflow  ||
        tx_fifo_underflow ||
        rx_fifo_overflow  ||
        rx_fifo_underflow;

    // -------------------------------------
    // Transmit FIFO
    // -------------------------------------

    uart_sync_fifo #(

        .DATA_WIDTH(11),
        .DEPTH(TX_FIFO_DEPTH),

        .ALMOST_FULL_LEVEL(TX_AF_LEVEL),
        .ALMOST_EMPTY_LEVEL(TX_AE_LEVEL)

    ) u_tx_fifo (

        .clk(clk),
        .rst_n(rst_n),

        .wr_data(tx_fifo_wr_data),
        .wr_en(tx_fifo_wr_en),
        .wr_ready(tx_fifo_wr_ready),

        .rd_data(tx_fifo_rd_data),
        .rd_en(tx_fifo_rd_en),
        .rd_valid(tx_fifo_rd_valid),

        .full(tx_fifo_full),
        .empty(tx_fifo_empty),

        .almost_full(tx_fifo_almost_full),
        .almost_empty(tx_fifo_almost_empty),

        .count(tx_fifo_count),

        .overflow(tx_fifo_overflow),
        .underflow(tx_fifo_underflow)

    );

    // -------------------------------------
    // Receive FIFO
    // -------------------------------------

    uart_sync_fifo #(

        .DATA_WIDTH(8),
        .DEPTH(RX_FIFO_DEPTH),

        .ALMOST_FULL_LEVEL(RX_AF_LEVEL),
        .ALMOST_EMPTY_LEVEL(RX_AE_LEVEL)

    ) u_rx_fifo (

        .clk(clk),
        .rst_n(rst_n),

        .wr_data(core_rx_data),
        .wr_en(rx_fifo_wr_en),
        .wr_ready(rx_fifo_wr_ready),

        .rd_data(rx_data),
        .rd_en(rx_fifo_rd_en),
        .rd_valid(rx_fifo_rd_valid),

        .full(rx_fifo_full),
        .empty(rx_fifo_empty),

        .almost_full(rx_fifo_almost_full),
        .almost_empty(rx_fifo_almost_empty),

        .count(rx_fifo_count),

        .overflow(rx_fifo_overflow),
        .underflow(rx_fifo_underflow)

    );

    // -------------------------------------
    // Existing verified full-duplex core
    // -------------------------------------

    uart_full_duplex_prog #(

        .CLK_FREQ_HZ(CLK_FREQ_HZ),
        .BAUD_RATE(BAUD_RATE)

    ) u_uart_core (

        .clk(clk),
        .rst_n(rst_n),

        .cfg_valid(cfg_valid),
        .cfg_baud(cfg_baud),
        .cfg_idle(cfg_idle),

        .cfg_allowed(cfg_allowed),
        .cfg_applied(cfg_applied),
        .cfg_rejected(cfg_rejected),
        .active_baud(active_baud),

        .tx_parity_mode(tx_fifo_rd_data[9:8]),
        .tx_two_stop_bits(tx_fifo_rd_data[10]),

        .rx_parity_mode(rx_parity_mode),
        .rx_two_stop_bits(rx_two_stop_bits),

        .tx_data(tx_fifo_rd_data[7:0]),

        .tx_valid(rst_n && tx_fifo_rd_valid),
        .tx_ready(core_tx_ready),

        .rx_data(core_rx_data),
        .rx_valid(core_rx_valid),
        .rx_ready(core_rx_ready),

        .tx_serial(tx_serial),
        .rx_serial(rx_serial),
        .rx_line_sync(rx_line_sync),

        .tx_busy(core_tx_busy),
        .tx_done(tx_done),

        .rx_busy(rx_busy),

        .parity_error(parity_error),
        .framing_error(framing_error),
        .overrun_error(overrun_error),
        .false_start(false_start),

        .uart_busy(),
        .rx_error(rx_error)

    );

endmodule




