`timescale 1ns / 1ps

module uart_baud_gen #(
    parameter int unsigned CLK_FREQ_HZ = 100_000_000,
    parameter int unsigned BAUD_RATE   = 115_200,
    parameter int unsigned OVERSAMPLE  = 16
)(
    input  logic clk,
    input  logic rst_n,
    output logic baud_tick,
    output logic os_tick
);

    localparam longint unsigned OS_FREQ =
        64'd1 * BAUD_RATE * OVERSAMPLE;

    localparam int ACC_WIDTH =
        (CLK_FREQ_HZ > 1) ? $clog2(CLK_FREQ_HZ) : 1;

    localparam int OS_WIDTH =
        (OVERSAMPLE > 1) ? $clog2(OVERSAMPLE) : 1;

    logic [ACC_WIDTH-1:0] phase_acc;
    logic [ACC_WIDTH:0]   phase_sum;
    logic [OS_WIDTH-1:0]  os_count;

    assign phase_sum = {1'b0, phase_acc} + OS_FREQ;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            phase_acc <= '0;
            os_count  <= '0;
            os_tick   <= 1'b0;
            baud_tick <= 1'b0;
        end
        else begin
            os_tick   <= 1'b0;
            baud_tick <= 1'b0;

            if (phase_sum >= CLK_FREQ_HZ) begin
                phase_acc <= phase_sum - CLK_FREQ_HZ;
                os_tick   <= 1'b1;

                if (os_count == OVERSAMPLE - 1) begin
                    os_count  <= '0;
                    baud_tick <= 1'b1;
                end
                else begin
                    os_count <= os_count + 1'b1;
                end
            end
            else begin
                phase_acc <= phase_sum;
            end
        end
    end

endmodule
