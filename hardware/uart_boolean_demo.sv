`timescale 1ns/1ps

module uart_boolean_demo (
    input  wire       clk,
    input  wire [0:0] btn,
    input  wire [4:0] sw,
    input  wire       UART_rxd,
    output wire       UART_txd,
    output wire [3:0] led
);

    (* ASYNC_REG="TRUE" *)
    reg [2:0] reset_pipe = 3'b000;

    always @(posedge clk or posedge btn[0]) begin
        if (btn[0])
            reset_pipe <= 3'b000;
        else
            reset_pipe <= {reset_pipe[1:0],1'b1};
    end

    wire rst_n = reset_pipe[2];

    (* ASYNC_REG="TRUE" *)
    reg [4:0] sw_meta = 0, sw_sync = 0;

    always @(posedge clk) begin
        sw_meta <= sw;
        sw_sync <= sw_meta;
    end

    typedef enum logic [3:0] {
        SETTLE,
        READ_VERSION,
        WAIT_IDLE,
        SET_BAUD,
        READ_BAUD,
        SET_CONTROL,
        READ_CONTROL,
        ENABLE_IRQ,
        READ_ERROR,
        READ_STATUS,
        READ_RX,
        WRITE_TX,
        FAILED
    } op_t;

    op_t op;

    logic access_phase;
    logic [5:0] settle_count;
    logic [31:0] selected_baud;
    logic [5:0] selected_control;
    logic [7:0] echo_byte;

    logic init_ok;
    logic activity;
    logic fault;

    logic PSEL, PENABLE, PWRITE;
    logic [11:0] PADDR;
    logic [31:0] PWDATA;

    wire [31:0] PRDATA;
    wire PREADY, PSLVERR, irq;

    function automatic [31:0] baud_of(
        input [1:0] mode
    );
        case(mode)
            2'b00: baud_of = 115200;
            2'b01: baud_of = 9600;
            2'b10: baud_of = 230400;
            default: baud_of = 1000000;
        endcase
    endfunction

    function automatic [1:0] parity_of(
        input [1:0] mode
    );
        parity_of = (mode == 2'b11) ?
                    2'b00 : mode;
    endfunction

    always_comb begin

        PSEL = rst_n &&
               (op != SETTLE) &&
               (op != FAILED);

        PENABLE = PSEL && access_phase;

        PWRITE = 0;
        PADDR = 0;
        PWDATA = 0;

        case(op)

            READ_VERSION: PADDR = 12'h024;

            WAIT_IDLE: PADDR = 12'h030;

            SET_BAUD: begin
                PADDR = 12'h028;
                PWRITE = 1;
                PWDATA = selected_baud;
            end

            READ_BAUD: PADDR = 12'h02C;

            SET_CONTROL: begin
                PADDR = 12'h008;
                PWRITE = 1;
                PWDATA = {26'b0,selected_control};
            end

            READ_CONTROL: PADDR = 12'h008;

            ENABLE_IRQ: begin
                PADDR = 12'h018;
                PWRITE = 1;
                PWDATA = 32'h7C8;
            end

            READ_ERROR: PADDR = 12'h014;

            READ_STATUS: PADDR = 12'h00C;

            READ_RX: PADDR = 12'h004;

            WRITE_TX: begin
                PADDR = 12'h000;
                PWRITE = 1;
                PWDATA = {24'b0,echo_byte};
            end

            default: begin end

        endcase
    end

    always_ff @(posedge clk) begin

        if (!rst_n) begin

            op <= SETTLE;
            access_phase <= 0;
            settle_count <= 0;

            selected_baud <= 115200;
            selected_control <= 0;

            echo_byte <= 0;
            init_ok <= 0;
            activity <= 0;
            fault <= 0;

        end else if (op == SETTLE) begin

            access_phase <= 0;

            if (&settle_count) begin

                selected_baud <= baud_of(sw_sync[1:0]);

                selected_control <= {
                    sw_sync[4],
                    parity_of(sw_sync[3:2]),
                    sw_sync[4],
                    parity_of(sw_sync[3:2])
                };

                op <= READ_VERSION;

            end else begin
                settle_count <= settle_count + 1'b1;
            end

        end else if (op != FAILED) begin

            if (!access_phase) begin

                access_phase <= 1;

            end else if (PREADY) begin

                access_phase <= 0;

                if (PSLVERR) begin

                    fault <= 1;
                    init_ok <= 0;
                    op <= FAILED;

                end else case(op)

                    READ_VERSION: begin
                        if (PRDATA == 32'h00010002)
                            op <= WAIT_IDLE;
                        else begin
                            fault <= 1;
                            op <= FAILED;
                        end
                    end

                    WAIT_IDLE: begin
                        if (PRDATA[0])
                            op <= SET_BAUD;
                    end

                    SET_BAUD: op <= READ_BAUD;

                    READ_BAUD: begin
                        if (PRDATA == selected_baud)
                            op <= SET_CONTROL;
                        else begin
                            fault <= 1;
                            op <= FAILED;
                        end
                    end

                    SET_CONTROL: op <= READ_CONTROL;

                    READ_CONTROL: begin
                        if (PRDATA == {26'b0,selected_control})
                            op <= ENABLE_IRQ;
                        else begin
                            fault <= 1;
                            op <= FAILED;
                        end
                    end

                    ENABLE_IRQ: begin
                        init_ok <= 1;
                        op <= READ_ERROR;
                    end

                    READ_ERROR: begin
                        if (PRDATA[4:0] != 0)
                            fault <= 1;
                        op <= READ_STATUS;
                    end

                    READ_STATUS: begin
                        if (PRDATA[13])
                            op <= READ_RX;
                        else
                            op <= READ_ERROR;
                    end

                    READ_RX: begin
                        echo_byte <= PRDATA[7:0];
                        op <= WRITE_TX;
                    end

                    WRITE_TX: begin
                        activity <= ~activity;
                        op <= READ_ERROR;
                    end

                    default: begin
                        fault <= 1;
                        init_ok <= 0;
                        op <= FAILED;
                    end

                endcase
            end
        end
    end

    uart_apb_irq_prog #(
        .CLK_FREQ_HZ(100000000),
        .BAUD_RATE(115200),
        .TX_FIFO_DEPTH(16),
        .RX_FIFO_DEPTH(16)
    ) dut (
        .PCLK(clk),
        .PRESETn(rst_n),
        .PADDR(PADDR),
        .PSEL(PSEL),
        .PENABLE(PENABLE),
        .PWRITE(PWRITE),
        .PWDATA(PWDATA),
        .PRDATA(PRDATA),
        .PREADY(PREADY),
        .PSLVERR(PSLVERR),
        .tx_serial(UART_txd),
        .rx_serial(UART_rxd),
        .irq(irq)
    );

    assign led = {
        irq,
        fault,
        activity,
        init_ok
    };

endmodule
