`timescale 1ns / 1ps

module uart_rx (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       os_tick,
    input  logic       rx_serial,

    output logic [7:0] rx_data,
    output logic       rx_valid,
    input  logic       rx_ready,

    output logic       rx_busy,
    output logic       framing_error,
    output logic       overrun_error,
    output logic       false_start
);

    // Two-stage asynchronous input synchronizer
    (* ASYNC_REG = "TRUE" *)
    logic rx_meta, rx_sync;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            rx_meta <= 1'b1;
            rx_sync <= 1'b1;
        end
        else begin
            rx_meta <= rx_serial;
            rx_sync <= rx_meta;
        end
    end

    typedef enum logic [2:0] {
        IDLE,
        START,
        DATA,
        STOP,
        WAIT_HIGH
    } state_t;

    state_t state;

    logic [3:0] sample_count;
    logic [2:0] bit_index;
    logic [1:0] vote_count;
    logic [7:0] shift_reg;

    logic majority_bit;
    logic center_sample;

    assign majority_bit = (vote_count >= 2'd2);

    assign center_sample =
        (sample_count == 4'd6) ||
        (sample_count == 4'd7) ||
        (sample_count == 4'd8);

    assign rx_busy = (state != IDLE);

    always_ff @(posedge clk) begin

        if (!rst_n) begin

            state         <= IDLE;
            sample_count  <= '0;
            bit_index     <= '0;
            vote_count    <= '0;
            shift_reg     <= '0;

            rx_data       <= '0;
            rx_valid      <= 1'b0;

            framing_error <= 1'b0;
            overrun_error <= 1'b0;
            false_start   <= 1'b0;

        end
        else begin

            // Error outputs are single-cycle pulses
            framing_error <= 1'b0;
            overrun_error <= 1'b0;
            false_start   <= 1'b0;

            // Consumer handshake
            if (rx_valid && rx_ready)
                rx_valid <= 1'b0;

            case (state)

                IDLE: begin

                    sample_count <= '0;
                    vote_count   <= '0;
                    bit_index    <= '0;

                    if (!rx_sync)
                        state <= START;

                end

                START: begin

                    if (os_tick) begin

                        if (center_sample)
                            vote_count <=
                                vote_count + {1'b0, rx_sync};

                        if (sample_count == 4'd9 &&
                            majority_bit) begin

                            false_start  <= 1'b1;
                            state        <= IDLE;
                            sample_count <= '0;
                            vote_count   <= '0;

                        end
                        else if (sample_count == 4'd15) begin

                            sample_count <= '0;
                            vote_count   <= '0;
                            state        <= DATA;

                        end
                        else begin

                            sample_count <= sample_count + 1'b1;

                        end

                    end

                end

                DATA: begin

                    if (os_tick) begin

                        if (center_sample)
                            vote_count <=
                                vote_count + {1'b0, rx_sync};

                        if (sample_count == 4'd9)
                            shift_reg[bit_index] <= majority_bit;

                        if (sample_count == 4'd15) begin

                            sample_count <= '0;
                            vote_count   <= '0;

                            if (bit_index == 3'd7)
                                state <= STOP;
                            else
                                bit_index <= bit_index + 1'b1;

                        end
                        else begin

                            sample_count <= sample_count + 1'b1;

                        end

                    end

                end

                STOP: begin

                    if (os_tick) begin

                        if (center_sample)
                            vote_count <=
                                vote_count + {1'b0, rx_sync};

                        if (sample_count == 4'd9) begin

                            sample_count <= '0;
                            vote_count   <= '0;

                            if (!majority_bit) begin

                                framing_error <= 1'b1;
                                state <= WAIT_HIGH;

                            end
                            else begin

                                if (!rx_valid || rx_ready) begin

                                    rx_data  <= shift_reg;
                                    rx_valid <= 1'b1;

                                end
                                else begin

                                    // Do not overwrite unread data
                                    overrun_error <= 1'b1;

                                end

                                state <= IDLE;

                            end

                        end
                        else begin

                            sample_count <= sample_count + 1'b1;

                        end

                    end

                end

                WAIT_HIGH: begin

                    if (rx_sync)
                        state <= IDLE;

                end

                default: begin

                    state        <= WAIT_HIGH;
                    sample_count <= '0;
                    bit_index    <= '0;
                    vote_count   <= '0;
                    shift_reg    <= '0;

                end

            endcase

        end

    end

endmodule
