`timescale 1ns / 1ps

module uart_rx_configurable (

    input  logic       clk,
    input  logic       rst_n,
    input  logic       os_tick,
    input  logic       rx_serial,

    input  logic [1:0] parity_mode,
    input  logic       two_stop_bits,

    output logic [7:0] rx_data,
    output logic       rx_valid,
    input  logic       rx_ready,

    output logic       rx_busy,

    output logic       parity_error,
    output logic       framing_error,
    output logic       overrun_error,
    output logic false_start,
    output logic rx_line_sync

);

    localparam logic [1:0] PARITY_NONE = 2'b00;
    localparam logic [1:0] PARITY_EVEN = 2'b01;
    localparam logic [1:0] PARITY_ODD  = 2'b10;

    typedef enum logic [2:0] {

        IDLE      = 3'b000,
        START     = 3'b001,
        DATA      = 3'b010,
        PARITY    = 3'b011,
        STOP1     = 3'b100,
        STOP2     = 3'b101,
        WAIT_HIGH = 3'b110

    } state_t;

    state_t state;

    // Asynchronous serial input synchronizer

    (* ASYNC_REG = "TRUE" *) logic rx_meta;
    (* ASYNC_REG = "TRUE" *) logic rx_sync;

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

    assign rx_line_sync = rx_sync;

    logic [3:0] sample_count;
    logic [1:0] vote_count;
    logic [2:0] bit_index;

    logic [7:0] shift_reg;

    logic [1:0] parity_reg;
    logic       stop_reg;

    logic       parity_bad;
    logic       majority_bit;
    logic       expected_parity;

    assign majority_bit = (vote_count >= 2);

    assign expected_parity =
        (parity_reg == PARITY_ODD) ?
        (~^shift_reg) : (^shift_reg);

    assign rx_busy = (state != IDLE);

    always_ff @(posedge clk) begin

        if (!rst_n) begin

            state         <= IDLE;

            sample_count  <= '0;
            vote_count    <= '0;
            bit_index     <= '0;

            shift_reg     <= '0;
            parity_reg    <= PARITY_NONE;
            stop_reg      <= 1'b0;
            parity_bad    <= 1'b0;

            rx_data       <= '0;
            rx_valid      <= 1'b0;

            parity_error  <= 1'b0;
            framing_error <= 1'b0;
            overrun_error <= 1'b0;
            false_start   <= 1'b0;

        end
        else begin

            // Single-cycle error event outputs

            parity_error  <= 1'b0;
            framing_error <= 1'b0;
            overrun_error <= 1'b0;
            false_start   <= 1'b0;

            // Consume previously received data

            if (rx_valid && rx_ready)
                rx_valid <= 1'b0;

            // Oversampling and majority voting

            if (os_tick &&
                (state == START  ||
                 state == DATA   ||
                 state == PARITY ||
                 state == STOP1  ||
                 state == STOP2)) begin

                sample_count <= sample_count + 1'b1;

                if (sample_count == 4'd6 ||
                    sample_count == 4'd7 ||
                    sample_count == 4'd8) begin

                    if (rx_sync)
                        vote_count <= vote_count + 1'b1;

                end

                if (sample_count == 4'd15) begin

                    sample_count <= '0;
                    vote_count   <= '0;

                end

            end

            case (state)

                IDLE: begin

                    sample_count <= '0;
                    vote_count   <= '0;
                    bit_index    <= '0;
                    parity_bad   <= 1'b0;

                    if (!rx_sync) begin

                        shift_reg <= '0;
                        stop_reg  <= two_stop_bits;

                        case (parity_mode)

                            PARITY_EVEN:
                                parity_reg <= PARITY_EVEN;

                            PARITY_ODD:
                                parity_reg <= PARITY_ODD;

                            default:
                                parity_reg <= PARITY_NONE;

                        endcase

                        state <= START;

                    end

                end

                START: begin

                    if (os_tick) begin

                        if (sample_count == 4'd9 &&
                            majority_bit) begin

                            false_start  <= 1'b1;
                            sample_count <= '0;
                            vote_count   <= '0;

                            state <= IDLE;

                        end
                        else if (sample_count == 4'd15) begin

                            state <= DATA;

                        end

                    end

                end

                DATA: begin

                    if (os_tick) begin

                        if (sample_count == 4'd9)
                            shift_reg[bit_index] <= majority_bit;

                        if (sample_count == 4'd15) begin

                            if (bit_index == 3'd7) begin

                                if (parity_reg == PARITY_NONE)
                                    state <= STOP1;
                                else
                                    state <= PARITY;

                            end
                            else begin

                                bit_index <= bit_index + 1'b1;

                            end

                        end

                    end

                end

                PARITY: begin

                    if (os_tick) begin

                        if (sample_count == 4'd9) begin

                            if (majority_bit != expected_parity)
                                parity_bad <= 1'b1;

                        end

                        if (sample_count == 4'd15)
                            state <= STOP1;

                    end

                end

                STOP1: begin

                    if (os_tick) begin

                        if (sample_count == 4'd9) begin

                            if (!majority_bit) begin

                                framing_error <= 1'b1;
                                state <= WAIT_HIGH;

                            end
                            else if (!stop_reg) begin

                                if (parity_bad) begin

                                    parity_error <= 1'b1;

                                end
                                else if (!rx_valid || rx_ready) begin

                                    rx_data  <= shift_reg;
                                    rx_valid <= 1'b1;

                                end
                                else begin

                                    overrun_error <= 1'b1;

                                end

                                state <= IDLE;

                            end

                        end

                        if (sample_count == 4'd15)
                            state <= STOP2;

                    end

                end

                STOP2: begin

                    if (os_tick &&
                        sample_count == 4'd9) begin

                        if (!majority_bit) begin

                            framing_error <= 1'b1;
                            state <= WAIT_HIGH;

                        end
                        else begin

                            if (parity_bad) begin

                                parity_error <= 1'b1;

                            end
                            else if (!rx_valid || rx_ready) begin

                                rx_data  <= shift_reg;
                                rx_valid <= 1'b1;

                            end
                            else begin

                                overrun_error <= 1'b1;

                            end

                            state <= IDLE;

                        end

                    end

                end

                WAIT_HIGH: begin

                    sample_count <= '0;
                    vote_count   <= '0;

                    if (rx_sync)
                        state <= IDLE;

                end

                default: begin

                    state        <= WAIT_HIGH;

                    sample_count <= '0;
                    vote_count   <= '0;
                    bit_index    <= '0;

                    shift_reg    <= '0;
                    parity_reg   <= PARITY_NONE;
                    stop_reg     <= 1'b0;
                    parity_bad   <= 1'b0;

                end

            endcase

        end

    end

endmodule

