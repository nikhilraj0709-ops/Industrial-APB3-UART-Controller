`timescale 1ns / 1ps

module uart_baud_programmable #(

    parameter int unsigned CLK_FREQ_HZ = 100_000_000,
    parameter int unsigned RESET_BAUD  = 115_200

)(

    input  logic clk,
    input  logic rst_n,

    // Runtime configuration interface

    input  logic        cfg_valid,
    input  logic [31:0] cfg_baud,
    input  logic        cfg_idle,

    output logic        cfg_allowed,
    output logic        cfg_applied,
    output logic        cfg_rejected,

    output logic [31:0] active_baud,

    // UART clock enables

    output logic baud_tick,
    output logic os_tick

);

    localparam int unsigned MAX_BAUD =
        CLK_FREQ_HZ / 16;

    localparam int ACC_WIDTH =
        (CLK_FREQ_HZ > 1) ?
        $clog2(CLK_FREQ_HZ) : 1;

    localparam int SUM_WIDTH =
        ACC_WIDTH + 1;

    logic [ACC_WIDTH-1:0] phase_acc;

    logic [SUM_WIDTH-1:0] phase_sum;
    logic [SUM_WIDTH-1:0] os_step;

    logic [3:0] os_count;

    // Static parameter protection

    initial begin

        if (CLK_FREQ_HZ < 16)
            $fatal(1,"INVALID CLOCK FREQUENCY");

        if ((RESET_BAUD == 0) ||
            (RESET_BAUD > MAX_BAUD))
            $fatal(1,"INVALID RESET BAUD");

    end

    // Accept only valid configuration while idle.

    assign cfg_allowed =

        rst_n &&
        cfg_idle &&
        (cfg_baud != 0) &&
        (cfg_baud <= MAX_BAUD);

    // Fractional 16x oversampling generator.

    assign os_step =
        SUM_WIDTH'(active_baud) << 4;

    assign phase_sum =
        {1'b0,phase_acc} + os_step;

    always_ff @(posedge clk) begin

        if (!rst_n) begin

            active_baud <= RESET_BAUD;

            phase_acc <= '0;
            os_count  <= '0;

            os_tick   <= 1'b0;
            baud_tick <= 1'b0;

            cfg_applied  <= 1'b0;
            cfg_rejected <= 1'b0;

        end else begin

            os_tick   <= 1'b0;
            baud_tick <= 1'b0;

            cfg_applied  <= 1'b0;
            cfg_rejected <= 1'b0;

            if (cfg_valid && cfg_allowed) begin

                // Atomic update and phase restart.

                active_baud <= cfg_baud;

                phase_acc <= '0;
                os_count  <= '0;

                cfg_applied <= 1'b1;

            end else begin

                // Rejected requests must not
                // interrupt the running generator.

                if (cfg_valid)
                    cfg_rejected <= 1'b1;

                if (phase_sum >=
                    SUM_WIDTH'(CLK_FREQ_HZ)) begin

                    phase_acc <= ACC_WIDTH'(
                        phase_sum -
                        SUM_WIDTH'(CLK_FREQ_HZ)
                    );

                    os_tick <= 1'b1;

                    if (os_count == 4'd15) begin

                        os_count <= '0;
                        baud_tick <= 1'b1;

                    end else begin

                        os_count <= os_count + 1'b1;

                    end

                end else begin

                    phase_acc <=
                        phase_sum[ACC_WIDTH-1:0];

                end

            end

        end

    end

endmodule
