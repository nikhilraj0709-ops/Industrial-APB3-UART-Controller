`timescale 1ns / 1ps

module apb_invalid_tx_width_tb;

    logic PCLK = 0;

    always #5 PCLK = ~PCLK;

    uart_apb #(
        .TX_FIFO_DEPTH(65536),
        .RX_FIFO_DEPTH(16)
    ) dut (
        .PCLK(PCLK),
        .PRESETn(1'b0),
        .PADDR(12'b0),
        .PSEL(1'b0),
        .PENABLE(1'b0),
        .PWRITE(1'b0),
        .PWDATA(32'b0),
        .PRDATA(),
        .PREADY(),
        .PSLVERR(),
        .tx_serial(),
        .rx_serial(1'b1)
    );

    initial begin

        #100;

        $fatal(1,
            "FAIL: INVALID TX WIDTH NOT REJECTED");

    end

endmodule


module apb_invalid_rx_width_tb;

    logic PCLK = 0;

    always #5 PCLK = ~PCLK;

    uart_apb #(
        .TX_FIFO_DEPTH(16),
        .RX_FIFO_DEPTH(65536)
    ) dut (
        .PCLK(PCLK),
        .PRESETn(1'b0),
        .PADDR(12'b0),
        .PSEL(1'b0),
        .PENABLE(1'b0),
        .PWRITE(1'b0),
        .PWDATA(32'b0),
        .PRDATA(),
        .PREADY(),
        .PSLVERR(),
        .tx_serial(),
        .rx_serial(1'b1)
    );

    initial begin

        #100;

        $fatal(1,
            "FAIL: INVALID RX WIDTH NOT REJECTED");

    end

endmodule

