`timescale 1ns/1ps

module apb_prog_invalid_tx_tb;

    uart_apb_irq_prog #(
        .TX_FIFO_DEPTH(65536),
        .RX_FIFO_DEPTH(16)
    ) dut (
        .PCLK(1'b0),
        .PRESETn(1'b0),
        .PSEL(1'b0),
        .PENABLE(1'b0),
        .PWRITE(1'b0),
        .PADDR(12'd0),
        .PWDATA(32'd0),
        .rx_serial(1'b1),
        .PRDATA(),
        .PREADY(),
        .PSLVERR(),
        .tx_serial(),
        .irq()
    );

    initial begin
        #100;
        $fatal(1,"EXPECTED APB GUARD NOT TRIGGERED");
    end

endmodule


module apb_prog_invalid_rx_tb;

    uart_apb_irq_prog #(
        .TX_FIFO_DEPTH(16),
        .RX_FIFO_DEPTH(65536)
    ) dut (
        .PCLK(1'b0),
        .PRESETn(1'b0),
        .PSEL(1'b0),
        .PENABLE(1'b0),
        .PWRITE(1'b0),
        .PADDR(12'd0),
        .PWDATA(32'd0),
        .rx_serial(1'b1),
        .PRDATA(),
        .PREADY(),
        .PSLVERR(),
        .tx_serial(),
        .irq()
    );

    initial begin
        #100;
        $fatal(1,"EXPECTED APB GUARD NOT TRIGGERED");
    end

endmodule
