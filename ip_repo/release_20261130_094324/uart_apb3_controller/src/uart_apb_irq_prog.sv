`timescale 1ns / 1ps

module uart_apb_irq_prog #(

    parameter int CLK_FREQ_HZ = 100_000_000,
    parameter int BAUD_RATE = 115_200,

    parameter int TX_FIFO_DEPTH = 16,
    parameter int RX_FIFO_DEPTH = 16,

    localparam int TX_CW = $clog2(TX_FIFO_DEPTH+1),
    localparam int RX_CW = $clog2(RX_FIFO_DEPTH+1)

)(

    // APB3 interface

    input  logic        PCLK,
    input  logic        PRESETn,

    input  logic [11:0] PADDR,
    input  logic        PSEL,
    input  logic        PENABLE,
    input  logic        PWRITE,

    input  logic [31:0] PWDATA,

    output logic [31:0] PRDATA,
    output logic        PREADY,
    output logic        PSLVERR,

    // UART serial interface

    output logic tx_serial,
    input  logic rx_serial,

    // Active-high processor interrupt.

    output logic irq

);

    // -----------------------------------------
    // Register address map
    // -----------------------------------------

    localparam logic [11:0] ADDR_TX_DATA =
        12'h000;

    localparam logic [11:0] ADDR_RX_DATA =
        12'h004;

    localparam logic [11:0] ADDR_CONTROL =
        12'h008;

    localparam logic [11:0] ADDR_STATUS =
        12'h00C;

    localparam logic [11:0] ADDR_FIFO_STATUS =
        12'h010;

    localparam logic [11:0] ADDR_ERROR_STATUS =
        12'h014;

    localparam logic [11:0] ADDR_IRQ_ENABLE =
        12'h018;

    localparam logic [11:0] ADDR_IRQ_STATUS =
        12'h01C;

    localparam logic [11:0] ADDR_IRQ_CLEAR =
        12'h020;

    localparam logic [11:0] ADDR_VERSION =
        12'h024;

    localparam logic [31:0] VERSION =
        32'h0001_0002;

    // FIFO count fields are 16 bits each.

    initial begin

        if (TX_CW > 16 || RX_CW > 16)

            $fatal(1, "FIFO count exceeds register width");

    end

    // -----------------------------------------
    // Internal configuration registers
    // -----------------------------------------

    logic [5:0] control_reg;

    logic [4:0] error_status_reg;

    logic [4:0] error_events;
    logic [4:0] error_clear_mask;

    // CONTROL register:
    //
    // [1:0] TX parity mode
    // [2]   TX two stop bits
    // [4:3] RX parity mode
    // [5]   RX two stop bits
    // [31:6] Reserved

    // -----------------------------------------
    // Buffered UART interface
    // -----------------------------------------

    logic [7:0] tx_data;
    logic tx_valid;
    logic tx_ready;

    logic [7:0] rx_data;
    logic rx_valid;
    logic rx_ready;

    logic tx_busy;
    logic tx_done;
    logic rx_busy;
    logic uart_busy;

    logic parity_error;
    logic framing_error;
    logic overrun_error;
    logic false_start;
    logic rx_error;

    logic tx_fifo_full;
    logic tx_fifo_empty;
    logic tx_fifo_almost_full;
    logic tx_fifo_almost_empty;

    logic [TX_CW-1:0] tx_fifo_count;

    logic rx_fifo_full;
    logic rx_fifo_empty;
    logic rx_fifo_almost_full;
    logic rx_fifo_almost_empty;

    logic [RX_CW-1:0] rx_fifo_count;

    logic tx_backpressure;
    logic rx_pending;
    logic fifo_internal_error;

    logic [10:0] irq_enable;
    logic [10:0] irq_status;
    logic [10:0] irq_pending;

    logic irq_enable_wr;
    logic irq_clear_wr;


    localparam logic [11:0] ADDR_BAUD_CONFIG = 12'h028;
    localparam logic [11:0] ADDR_BAUD_ACTIVE = 12'h02C;
    localparam logic [11:0] ADDR_BAUD_STATUS = 12'h030;

    logic cfg_valid;
    logic cfg_idle;
    logic cfg_allowed;
    logic cfg_applied;
    logic cfg_rejected;

    logic [31:0] active_baud;

    logic apb_access;
    logic apb_complete;

    assign apb_access =
        PRESETn && PSEL && PENABLE;

    assign apb_complete =
        apb_access && PREADY;

    // -----------------------------------------
    // TX and RX data transfers
    // -----------------------------------------

    assign tx_data = PWDATA[7:0];

    assign tx_valid =
        apb_access &&
        PWRITE &&
        (PADDR == ADDR_TX_DATA);

    assign rx_ready =
        apb_complete &&
        !PWRITE &&
        !PSLVERR &&
        (PADDR == ADDR_RX_DATA);

    // -----------------------------------------
    // APB address decode and response
    // -----------------------------------------

    always_comb begin

        PRDATA = 32'h0000_0000;

        PREADY = 1'b1;

        PSLVERR = 1'b0;

        if (apb_access) begin

            if (PWRITE) begin

                case (PADDR)

                    ADDR_TX_DATA: begin

                        // Insert wait states while
                        // the TX FIFO cannot accept.

                        PREADY = tx_ready;

                    end

                    ADDR_CONTROL: begin

                        PREADY = 1'b1;

                    end

                    ADDR_ERROR_STATUS: begin

                        PREADY = 1'b1;

                    end

                    ADDR_IRQ_ENABLE: begin

                        PREADY = 1'b1;

                    end

                    ADDR_BAUD_CONFIG: begin

                        PREADY = 1'b1;
                        PSLVERR = !cfg_allowed;

                    end

                    ADDR_IRQ_CLEAR: begin

                        PREADY = 1'b1;

                    end

                    default: begin

                        PSLVERR = 1'b1;

                    end

                endcase

            end else begin

                case (PADDR)

                    ADDR_RX_DATA: begin

                        if (rx_valid)

                            PRDATA = {24'b0,rx_data};

                        else

                            PSLVERR = 1'b1;

                    end

                    ADDR_CONTROL: begin

                        PRDATA = {26'b0,control_reg};

                    end

                    ADDR_STATUS: begin

                        PRDATA[0] = tx_busy;
                        PRDATA[1] = rx_busy;
                        PRDATA[2] = uart_busy;

                        PRDATA[3] = tx_fifo_full;
                        PRDATA[4] = tx_fifo_empty;

                        PRDATA[5] = rx_fifo_full;
                        PRDATA[6] = rx_fifo_empty;

                        PRDATA[7] = tx_fifo_almost_full;
                        PRDATA[8] = tx_fifo_almost_empty;

                        PRDATA[9] = rx_fifo_almost_full;
                        PRDATA[10] = rx_fifo_almost_empty;

                        PRDATA[11] = rx_pending;

                        PRDATA[12] = tx_ready;
                        PRDATA[13] = rx_valid;

                        PRDATA[14] =
                            |error_status_reg;

                    end

                    ADDR_FIFO_STATUS: begin

                        PRDATA[15:0] =
                            16'(tx_fifo_count);

                        PRDATA[31:16] =
                            16'(rx_fifo_count);

                    end

                    ADDR_ERROR_STATUS: begin

                        PRDATA =
                            {27'b0,error_status_reg};

                    end

                    ADDR_IRQ_ENABLE: begin

                        PRDATA = {21'b0,irq_enable};

                    end

                    ADDR_IRQ_STATUS: begin

                        PRDATA = {21'b0,irq_status};

                    end

                    ADDR_BAUD_CONFIG,
                    ADDR_BAUD_ACTIVE: begin

                        PRDATA = active_baud;

                    end

                    ADDR_BAUD_STATUS: begin

                        PRDATA = {31'b0,cfg_idle};

                    end

                    ADDR_VERSION: begin

                        PRDATA = VERSION;

                    end

                    default: begin

                        PSLVERR = 1'b1;

                    end

                endcase

            end

        end

    end

    // -----------------------------------------
    // Sticky error status register
    // -----------------------------------------

    // ERROR_STATUS:
    //
    // [0] Parity error
    // [1] Framing error
    // [2] Overrun error
    // [3] False start
    // [4] Internal FIFO error
    //
    // Write one to clear.
    // Hardware error events have priority.

    assign error_events = {

        fifo_internal_error,
        false_start,
        overrun_error,
        framing_error,
        parity_error

    };

    always_comb begin

        error_clear_mask = 5'b00000;

        if (apb_complete &&
            PWRITE &&
            !PSLVERR &&
            PADDR == ADDR_ERROR_STATUS)

            error_clear_mask = PWDATA[4:0];

    end

    // -----------------------------------------
    // Register updates
    // -----------------------------------------

    always_ff @(posedge PCLK) begin

        if (!PRESETn) begin

            control_reg <= 6'b000000;

            error_status_reg <= 5'b00000;

        end else begin

            if (apb_complete &&
                PWRITE &&
                !PSLVERR &&
                PADDR == ADDR_CONTROL)

                control_reg <= PWDATA[5:0];

            error_status_reg <=

                (error_status_reg &
                 ~error_clear_mask)

                | error_events;

        end

    end

    // -----------------------------------------
    // Existing verified buffered UART
    // -----------------------------------------


    // A configuration request is issued only
    // on the completed APB access cycle.

    assign cfg_valid =
        apb_complete &&
        PWRITE &&
        (PADDR == ADDR_BAUD_CONFIG);

    uart_buffered_prog #(

        .CLK_FREQ_HZ(CLK_FREQ_HZ),

        .BAUD_RATE(BAUD_RATE),

        .TX_FIFO_DEPTH(TX_FIFO_DEPTH),

        .RX_FIFO_DEPTH(RX_FIFO_DEPTH)

    ) u_buffered (

        .clk(PCLK),
        .rst_n(PRESETn),

        .cfg_valid(cfg_valid),
        .cfg_baud(PWDATA),

        .cfg_idle(cfg_idle),
        .cfg_allowed(cfg_allowed),
        .cfg_applied(cfg_applied),
        .cfg_rejected(cfg_rejected),
        .active_baud(active_baud),

        .tx_data(tx_data),
        .tx_valid(tx_valid),
        .tx_ready(tx_ready),

        .tx_parity_mode(control_reg[1:0]),
        .tx_two_stop_bits(control_reg[2]),

        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_ready(rx_ready),

        .rx_parity_mode(control_reg[4:3]),
        .rx_two_stop_bits(control_reg[5]),

        .tx_serial(tx_serial),
        .rx_serial(rx_serial),

        .tx_busy(tx_busy),
        .tx_done(tx_done),

        .rx_busy(rx_busy),
        .uart_busy(uart_busy),

        .parity_error(parity_error),
        .framing_error(framing_error),
        .overrun_error(overrun_error),
        .false_start(false_start),
        .rx_error(rx_error),

        .tx_fifo_full(tx_fifo_full),
        .tx_fifo_empty(tx_fifo_empty),

        .tx_fifo_almost_full(
            tx_fifo_almost_full
        ),

        .tx_fifo_almost_empty(
            tx_fifo_almost_empty
        ),

        .tx_fifo_count(tx_fifo_count),

        .rx_fifo_full(rx_fifo_full),
        .rx_fifo_empty(rx_fifo_empty),

        .rx_fifo_almost_full(
            rx_fifo_almost_full
        ),

        .rx_fifo_almost_empty(
            rx_fifo_almost_empty
        ),

        .rx_fifo_count(rx_fifo_count),

        .tx_backpressure(tx_backpressure),
        .rx_pending(rx_pending),

        .fifo_internal_error(
            fifo_internal_error
        )

    );


    // -----------------------------------------
    // Interrupt register access
    // -----------------------------------------

    // Update interrupt registers only on a
    // successfully completed APB write.

    assign irq_enable_wr =

        apb_complete &&
        PWRITE &&
        !PSLVERR &&
        (PADDR == ADDR_IRQ_ENABLE);

    assign irq_clear_wr =

        apb_complete &&
        PWRITE &&
        !PSLVERR &&
        (PADDR == ADDR_IRQ_CLEAR);

    // -----------------------------------------
    // Existing verified interrupt controller
    // -----------------------------------------

    uart_irq_controller u_irq_controller (

        .clk(PCLK),
        .rst_n(PRESETn),

        .tx_fifo_empty(tx_fifo_empty),

        .tx_fifo_almost_empty(
            tx_fifo_almost_empty
        ),

        .rx_data_available(rx_valid),

        .rx_fifo_almost_full(
            rx_fifo_almost_full
        ),

        .rx_fifo_full(rx_fifo_full),

        .tx_done(tx_done),

        .parity_error(parity_error),

        .framing_error(framing_error),

        .overrun_error(overrun_error),

        .false_start(false_start),

        .fifo_internal_error(
            fifo_internal_error
        ),

        .irq_enable_wr(irq_enable_wr),

        .irq_enable_wdata(PWDATA[10:0]),

        .irq_clear_wr(irq_clear_wr),

        .irq_clear_wdata(PWDATA[10:0]),

        .irq_enable(irq_enable),

        .irq_status(irq_status),

        .irq_pending(irq_pending),

        .irq(irq)

    );

endmodule


