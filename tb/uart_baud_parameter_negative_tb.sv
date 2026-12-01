`timescale 1ns/1ps

module baud_invalid_clock_tb;

    uart_baud_programmable #(
        .CLK_FREQ_HZ(8),
        .RESET_BAUD(1)
    ) dut (
        .clk(1'b0),
        .rst_n(1'b0),
        .cfg_valid(1'b0),
        .cfg_baud(32'd0),
        .cfg_idle(1'b0)
    );

    initial begin
        #100;
        $fatal(1,"EXPECTED CLOCK GUARD NOT TRIGGERED");
    end

endmodule


module baud_zero_reset_tb;

    uart_baud_programmable #(
        .CLK_FREQ_HZ(100000000),
        .RESET_BAUD(0)
    ) dut (
        .clk(1'b0),
        .rst_n(1'b0),
        .cfg_valid(1'b0),
        .cfg_baud(32'd0),
        .cfg_idle(1'b0)
    );

    initial begin
        #100;
        $fatal(1,"EXPECTED RESET GUARD NOT TRIGGERED");
    end

endmodule


module baud_excess_reset_tb;

    uart_baud_programmable #(
        .CLK_FREQ_HZ(100000000),
        .RESET_BAUD(6250001)
    ) dut (
        .clk(1'b0),
        .rst_n(1'b0),
        .cfg_valid(1'b0),
        .cfg_baud(32'd0),
        .cfg_idle(1'b0)
    );

    initial begin
        #100;
        $fatal(1,"EXPECTED MAX BAUD GUARD NOT TRIGGERED");
    end

endmodule
