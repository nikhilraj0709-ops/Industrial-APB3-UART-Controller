`timescale 1ns / 1ps

module uart_tx_coverage (
    input logic clk,
    input logic rst_n,
    input logic tx_valid,
    input logic tx_ready,
    input logic [7:0] tx_data
);

    covergroup cg_uart_tx;

        option.per_instance = 1;
        option.get_inst_coverage = 1;

        cp_data: coverpoint tx_data {
            bins all_values[256] = {[0:255]};
        }

        cp_pattern: coverpoint tx_data {
            bins all_zero = {8'h00};
            bins all_one  = {8'hFF};
            bins alt_55   = {8'h55};
            bins alt_AA   = {8'hAA};
            bins alt_A5   = {8'hA5};
            bins alt_5A   = {8'h5A};
            bins others   = default;
        }

        cp_msb: coverpoint tx_data[7] {
            bins zero = {0};
            bins one  = {1};
        }

        cp_lsb: coverpoint tx_data[0] {
            bins zero = {0};
            bins one  = {1};
        }

        cross_msb_lsb: cross cp_msb, cp_lsb;

    endgroup

    cg_uart_tx cov = new();

    always @(posedge clk) begin
        if (rst_n && tx_valid && tx_ready)
            cov.sample();
    end

    function real get_coverage();
        return cov.get_inst_coverage();
    endfunction

endmodule

