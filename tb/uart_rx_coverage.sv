`timescale 1ns / 1ps

module uart_rx_coverage (
    input logic clk,
    input logic rst_n,

    input logic [7:0] rx_data,

    input logic rx_valid,
    input logic rx_ready,
    input logic rx_busy,

    input logic framing_error,
    input logic overrun_error,
    input logic false_start,

    input logic [2:0] rx_state
);

    // Received byte coverage

    covergroup cg_rx_data @(posedge clk);

        option.per_instance = 1;

        cp_data: coverpoint rx_data
            iff (rst_n && rx_valid && rx_ready) {

            bins all_bytes[] = {[0:255]};

        }

    endgroup

    // Handshake coverage

    covergroup cg_handshake @(posedge clk);

        option.per_instance = 1;

        cp_valid: coverpoint rx_valid
            iff (rst_n) {

            bins low = {0};
            bins high = {1};

        }

        cp_ready: coverpoint rx_ready
            iff (rst_n) {

            bins low = {0};
            bins high = {1};

        }

        valid_ready_cross:
            cross cp_valid, cp_ready;

    endgroup

    // Error event coverage

    covergroup cg_errors @(posedge clk);

        option.per_instance = 1;

        cp_framing: coverpoint framing_error
            iff (rst_n) {

            bins detected = {1};

        }

        cp_overrun: coverpoint overrun_error
            iff (rst_n) {

            bins detected = {1};

        }

        cp_false_start: coverpoint false_start
            iff (rst_n) {

            bins detected = {1};

        }

    endgroup

    // Legal receiver state coverage

    covergroup cg_fsm @(posedge clk);

        option.per_instance = 1;

        cp_state: coverpoint rx_state
            iff (rst_n) {

            bins idle      = {3'b000};
            bins start_bit = {3'b001};
            bins data_bits = {3'b010};
            bins stop_bit  = {3'b011};
            bins wait_high = {3'b100};

            ignore_bins fault_states = {
                3'b101,
                3'b110,
                3'b111
            };

        }

    endgroup

    // Explicit transaction-level coverage

    covergroup cg_baud_pattern with function sample(
        logic [7:0] data,
        int mismatch
    );

        option.per_instance = 1;

        cp_pattern: coverpoint data {

            bins zero        = {8'h00};
            bins ones        = {8'hFF};
            bins alternating1 = {8'h55};
            bins alternating2 = {8'hAA};
            bins mixed1      = {8'hA5};
            bins mixed2      = {8'h5A};

            

        }

        cp_mismatch: coverpoint mismatch {

            bins nominal = {0};
            bins minus3  = {-3};
            bins minus2  = {-2};
            bins minus1  = {-1};
            bins plus1   = {1};
            bins plus2   = {2};
            bins plus3   = {3};

        }

        pattern_baud_cross:
            cross cp_pattern, cp_mismatch;

    endgroup

    cg_rx_data data_cov = new();

    cg_handshake handshake_cov = new();

    cg_errors error_cov = new();

    cg_fsm fsm_cov = new();

    cg_baud_pattern baud_cov = new();

    task automatic sample_baud(
        input logic [7:0] data,
        input int mismatch
    );

        baud_cov.sample(data, mismatch);

    endtask

    final begin

        $display("======================================");
        $display("UART RX FUNCTIONAL COVERAGE SUMMARY");
        $display("======================================");

        $display("Data coverage      : %0.2f%%",
                 data_cov.get_inst_coverage());

        $display("Handshake coverage : %0.2f%%",
                 handshake_cov.get_inst_coverage());

        $display("Error coverage     : %0.2f%%",
                 error_cov.get_inst_coverage());

        $display("FSM coverage       : %0.2f%%",
                 fsm_cov.get_inst_coverage());

        $display("Baud cross coverage: %0.2f%%",
                 baud_cov.get_inst_coverage());

        $display("======================================");

    end

endmodule

