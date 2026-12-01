`timescale 1ns / 1ps

module uart_tx #(
    parameter int unsigned DATA_WIDTH = 8
)(
    input  logic clk,
    input  logic rst_n,
    input  logic baud_tick,

    input  logic tx_valid,
    input  logic [DATA_WIDTH-1:0] tx_data,

    output logic tx_ready,
    output logic tx_serial,
    output logic tx_busy,
    output logic tx_done
);

    localparam int BIT_COUNT_WIDTH =
        (DATA_WIDTH > 1) ? $clog2(DATA_WIDTH) : 1;

    typedef enum logic [2:0] {
        IDLE,
        WAIT_TICK,
        START,
        DATA,
        STOP
    } state_t;

    state_t state;

    logic [DATA_WIDTH-1:0] data_reg;
    logic [BIT_COUNT_WIDTH-1:0] bit_index;

    assign tx_ready = rst_n && (state == IDLE);
    assign tx_busy  = (state != IDLE);

    always_ff @(posedge clk) begin

        if (!rst_n) begin
            state     <= IDLE;
            data_reg  <= '0;
            bit_index <= '0;
            tx_serial <= 1'b1;
            tx_done   <= 1'b0;
        end

        else begin

            tx_done <= 1'b0;

            case (state)

                IDLE: begin
                    tx_serial <= 1'b1;
                    bit_index <= '0;

                    if (tx_valid && tx_ready) begin
                        data_reg <= tx_data;
                        state    <= WAIT_TICK;
                    end
                end

                WAIT_TICK: begin
                    if (baud_tick) begin
                        tx_serial <= 1'b0;
                        state     <= START;
                    end
                end

                START: begin
                    if (baud_tick) begin
                        tx_serial <= data_reg[0];
                        bit_index <= '0;
                        state     <= DATA;
                    end
                end

                DATA: begin
                    if (baud_tick) begin

                        if (bit_index == DATA_WIDTH - 1) begin
                            tx_serial <= 1'b1;
                            state     <= STOP;
                        end

                        else begin
                            bit_index <= bit_index + 1'b1;
                            tx_serial <=
                                data_reg[bit_index + 1'b1];
                        end

                    end
                end

                STOP: begin
                    if (baud_tick) begin
                        tx_serial <= 1'b1;
                        tx_done   <= 1'b1;
                        state     <= IDLE;
                    end
                end

                default: begin
                    state     <= IDLE;
                    tx_serial <= 1'b1;
                    bit_index <= '0;
                    data_reg  <= '0;
                end

            endcase

        end
    end

endmodule
