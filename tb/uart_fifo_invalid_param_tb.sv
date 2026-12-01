`timescale 1ns / 1ps

module fifo_invalid_width_tb;

    uart_sync_fifo #(
        .DATA_WIDTH(0)
    ) dut (
        .clk(1'b0),
        .rst_n(1'b0),
        .wr_data('0),
        .wr_en(1'b0),
        .rd_en(1'b0)
    );

    initial begin
        #100;
        $fatal(1, "TEST FAILED: Invalid parameter not rejected");
    end

endmodule

module fifo_invalid_depth_tb;

    uart_sync_fifo #(
        .DEPTH(1)
    ) dut (
        .clk(1'b0),
        .rst_n(1'b0),
        .wr_data('0),
        .wr_en(1'b0),
        .rd_en(1'b0)
    );

    initial begin
        #100;
        $fatal(1, "TEST FAILED: Invalid parameter not rejected");
    end

endmodule

module fifo_invalid_af_low_tb;

    uart_sync_fifo #(
        .ALMOST_FULL_LEVEL(0)
    ) dut (
        .clk(1'b0),
        .rst_n(1'b0),
        .wr_data('0),
        .wr_en(1'b0),
        .rd_en(1'b0)
    );

    initial begin
        #100;
        $fatal(1, "TEST FAILED: Invalid parameter not rejected");
    end

endmodule

module fifo_invalid_af_high_tb;

    uart_sync_fifo #(
        .ALMOST_FULL_LEVEL(17)
    ) dut (
        .clk(1'b0),
        .rst_n(1'b0),
        .wr_data('0),
        .wr_en(1'b0),
        .rd_en(1'b0)
    );

    initial begin
        #100;
        $fatal(1, "TEST FAILED: Invalid parameter not rejected");
    end

endmodule

module fifo_invalid_ae_low_tb;

    uart_sync_fifo #(
        .ALMOST_EMPTY_LEVEL(-1)
    ) dut (
        .clk(1'b0),
        .rst_n(1'b0),
        .wr_data('0),
        .wr_en(1'b0),
        .rd_en(1'b0)
    );

    initial begin
        #100;
        $fatal(1, "TEST FAILED: Invalid parameter not rejected");
    end

endmodule

module fifo_invalid_ae_high_tb;

    uart_sync_fifo #(
        .ALMOST_EMPTY_LEVEL(16)
    ) dut (
        .clk(1'b0),
        .rst_n(1'b0),
        .wr_data('0),
        .wr_en(1'b0),
        .rd_en(1'b0)
    );

    initial begin
        #100;
        $fatal(1, "TEST FAILED: Invalid parameter not rejected");
    end

endmodule

