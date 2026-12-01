`timescale 1ns / 1ps

module uart_tx_configurable (

    input  logic       clk,
    input  logic       rst_n,
    input  logic       baud_tick,

    input  logic       tx_valid,
    input  logic [7:0] tx_data,

    input  logic [1:0] parity_mode,
    input  logic       two_stop_bits,

    output logic       tx_ready,
    output logic       tx_serial,
    output logic       tx_busy,
    output logic       tx_done

);

    localparam logic [1:0] PARITY_NONE = 2'b00;
    localparam logic [1:0] PARITY_EVEN = 2'b01;
    localparam logic [1:0] PARITY_ODD  = 2'b10;

    typedef enum logic [2:0] {

        IDLE,
        WAIT_TICK,
        START,
        DATA,
        PARITY,
        STOP1,
        STOP2

    } state_t;

    state_t state;

    logic [7:0] data_reg;
    logic [2:0] bit_index;

    logic [1:0] parity_reg;
    logic       parity_bit;
    logic       stop_reg;

    logic final_stop_boundary;

    // Accept a new frame at the exact boundary
    // where the previous final stop bit completes.

    assign final_stop_boundary =
        baud_tick &&
        (
            ((state == STOP1) && !stop_reg) ||
            (state == STOP2)
        );

    assign tx_ready =
        rst_n &&
        (
            (state == IDLE) ||
            final_stop_boundary
        );

    assign tx_busy = (state != IDLE);

    always_ff @(posedge clk) begin

        if (!rst_n) begin

            state      <= IDLE;
            data_reg   <= '0;
            bit_index  <= '0;

            parity_reg <= PARITY_NONE;
            parity_bit <= 1'b0;
            stop_reg   <= 1'b0;

            tx_serial  <= 1'b1;
            tx_done    <= 1'b0;

        end else begin

            tx_done <= 1'b0;

            // Latch each accepted FIFO entry,
            // including its individual format.

            if (tx_valid && tx_ready) begin

                data_reg <= tx_data;
                stop_reg <= two_stop_bits;
                bit_index <= '0;

                case (parity_mode)

                    PARITY_EVEN: begin
                        parity_reg <= PARITY_EVEN;
                        parity_bit <= ^tx_data;
                    end

                    PARITY_ODD: begin
                        parity_reg <= PARITY_ODD;
                        parity_bit <= ~^tx_data;
                    end

                    default: begin
                        parity_reg <= PARITY_NONE;
                        parity_bit <= 1'b0;
                    end

                endcase

            end

            case (state)

                IDLE: begin

                    tx_serial <= 1'b1;
                    bit_index <= '0;

                    if (tx_valid && tx_ready) begin

                        if (baud_tick) begin

                            tx_serial <= 1'b0;
                            state <= START;

                        end else begin

                            state <= WAIT_TICK;

                        end

                    end

                end

                WAIT_TICK: begin

                    if (baud_tick) begin

                        tx_serial <= 1'b0;
                        state <= START;

                    end

                end

                START: begin

                    if (baud_tick) begin

                        tx_serial <= data_reg[0];
                        bit_index <= '0;
                        state <= DATA;

                    end

                end

                DATA: begin

                    if (baud_tick) begin

                        if (bit_index == 3'd7) begin

                            if (parity_reg != PARITY_NONE) begin

                                tx_serial <= parity_bit;
                                state <= PARITY;

                            end else begin

                                tx_serial <= 1'b1;
                                state <= STOP1;

                            end

                        end else begin

                            bit_index <= bit_index + 1'b1;

                            tx_serial <=
                                data_reg[bit_index + 1'b1];

                        end

                    end

                end

                PARITY: begin

                    if (baud_tick) begin

                        tx_serial <= 1'b1;
                        state <= STOP1;

                    end

                end

                STOP1: begin

                    if (baud_tick) begin

                        if (stop_reg) begin

                            tx_serial <= 1'b1;
                            state <= STOP2;

                        end else begin

                            tx_done <= 1'b1;

                            if (tx_valid && tx_ready) begin

                                tx_serial <= 1'b0;
                                state <= START;

                            end else begin

                                tx_serial <= 1'b1;
                                state <= IDLE;

                            end

                        end

                    end

                end

                STOP2: begin

                    if (baud_tick) begin

                        tx_done <= 1'b1;

                        if (tx_valid && tx_ready) begin

                            tx_serial <= 1'b0;
                            state <= START;

                        end else begin

                            tx_serial <= 1'b1;
                            state <= IDLE;

                        end

                    end

                end

                default: begin

                    state      <= IDLE;
                    data_reg   <= '0;
                    bit_index  <= '0;

                    parity_reg <= PARITY_NONE;
                    parity_bit <= 1'b0;
                    stop_reg   <= 1'b0;

                    tx_serial  <= 1'b1;
                    tx_done    <= 1'b0;

                end

            endcase

        end

    end

endmodule
