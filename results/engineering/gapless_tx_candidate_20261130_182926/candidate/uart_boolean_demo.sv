`timescale 1ns/1ps

module uart_boolean_demo (
    input  wire       clk,
    input  wire [0:0] btn,
    input  wire [4:0] sw,
    input  wire       UART_rxd,
    output wire       UART_txd,
    output wire [3:0] led,
    output logic [3:0] D0_AN,
    output logic [7:0] D0_SEG,
    output logic [3:0] D1_AN,
    output logic [7:0] D1_SEG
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

    logic [7:0] last_rx;
    logic [7:0] last_tx;
    logic       data_seen;

    logic [31:0] actual_baud;
    logic [4:0]  last_error;
    logic [3:0]  fault_stage;
    logic [11:0] fault_address;

    logic [15:0] display0_word;
    logic [15:0] display1_word;

    logic [16:0] scan_counter;
    wire  [1:0] scan_digit = scan_counter[16:15];

    logic [3:0] digit0;
    logic [3:0] digit1;

    logic show_error;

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

            last_rx <= 0;
            last_tx <= 0;
            data_seen <= 0;

            actual_baud <= 0;
            last_error <= 0;
            fault_stage <= 0;
            fault_address <= 0;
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

                    fault_stage <= op;
                    fault_address <= PADDR;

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
                        actual_baud <= PRDATA;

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

                        last_error <= PRDATA[4:0];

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
                        last_rx <= PRDATA[7:0];
                        op <= WRITE_TX;
                    end

                    WRITE_TX: begin

                        last_tx <= echo_byte;
                        data_seen <= 1;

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

    // Active-low common-anode seven-segment decoder.
    // SEG[7:0] = {DP,G,F,E,D,C,B,A}

    function automatic [7:0] hex_seg(
        input [3:0] value
    );
        case (value)
            4'h0: hex_seg = 8'hC0;
            4'h1: hex_seg = 8'hF9;
            4'h2: hex_seg = 8'hA4;
            4'h3: hex_seg = 8'hB0;
            4'h4: hex_seg = 8'h99;
            4'h5: hex_seg = 8'h92;
            4'h6: hex_seg = 8'h82;
            4'h7: hex_seg = 8'hF8;
            4'h8: hex_seg = 8'h80;
            4'h9: hex_seg = 8'h90;
            4'hA: hex_seg = 8'h88;
            4'hB: hex_seg = 8'h83;
            4'hC: hex_seg = 8'hC6;
            4'hD: hex_seg = 8'hA1;
            4'hE: hex_seg = 8'h86;
            4'hF: hex_seg = 8'h8E;
            default: hex_seg = 8'hFF;
        endcase
    endfunction

    // Display actual BAUD_ACTIVE readback in decimal.
    // Lookup table avoids large binary-to-BCD logic.

    always_comb begin

        display0_word = 16'h0000;
        display1_word = 16'h0000;

        show_error = fault;

        if (fault) begin

            // Right display:
            // error flags or failed APB address.

            if (last_error != 0)
                display1_word = {11'b0,last_error};
            else
                display1_word =
                    {fault_stage,fault_address};

        end else if (data_seen) begin

            display0_word = {8'h00,last_rx};
            display1_word = {8'h00,last_tx};

        end else begin

            case (actual_baud)

                32'd9600: begin
                    display0_word = 16'h0000;
                    display1_word = 16'h9600;
                end

                32'd115200: begin
                    display0_word = 16'h0011;
                    display1_word = 16'h5200;
                end

                32'd230400: begin
                    display0_word = 16'h0023;
                    display1_word = 16'h0400;
                end

                32'd1000000: begin
                    display0_word = 16'h0100;
                    display1_word = 16'h0000;
                end

                default: begin
                    display0_word = 16'h0000;
                    display1_word = 16'h0000;
                end

            endcase

        end
    end

    // Multiplex refresh:
    // 100 MHz / 131072 = approximately 763 Hz
    // complete four-digit refresh frequency.

    always_ff @(posedge clk) begin

        if (!rst_n)
            scan_counter <= 0;
        else
            scan_counter <= scan_counter + 1'b1;

    end

    always_comb begin

        digit0 = 0;
        digit1 = 0;

        case (scan_digit)

            2'd0: begin
                digit0 = display0_word[3:0];
                digit1 = display1_word[3:0];
            end

            2'd1: begin
                digit0 = display0_word[7:4];
                digit1 = display1_word[7:4];
            end

            2'd2: begin
                digit0 = display0_word[11:8];
                digit1 = display1_word[11:8];
            end

            2'd3: begin
                digit0 = display0_word[15:12];
                digit1 = display1_word[15:12];
            end

        endcase

    end

    // Registered outputs with blanking between digits
    // to avoid transition ghosting.

    always_ff @(posedge clk) begin

        if (!rst_n) begin

            D0_AN <= 4'b1111;
            D1_AN <= 4'b1111;

            D0_SEG <= 8'hFF;
            D1_SEG <= 8'hFF;

        end else if (scan_counter[14:0] == 0) begin

            D0_AN <= 4'b1111;
            D1_AN <= 4'b1111;

        end else if (scan_counter[14:0] == 16) begin

            D0_SEG <= hex_seg(digit0);
            D1_SEG <= hex_seg(digit1);

            if (show_error) begin

                case (scan_digit)
                    2'd3: D0_SEG <= 8'h86;
                    2'd2: D0_SEG <= 8'hAF;
                    2'd1: D0_SEG <= 8'hAF;
                    2'd0: D0_SEG <= 8'hFF;
                endcase

            end

        end else if (scan_counter[14:0] == 32) begin

            D0_AN <= ~(4'b0001 << scan_digit);
            D1_AN <= ~(4'b0001 << scan_digit);

        end
    end

endmodule

