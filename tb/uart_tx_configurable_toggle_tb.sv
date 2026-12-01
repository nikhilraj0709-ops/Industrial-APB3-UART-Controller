`timescale 1ns / 1ps

module uart_tx_configurable_toggle_tb;

    logic clk = 0;
    logic rst_n = 0;

    logic baud_tick, os_tick;

    logic tx_valid = 0;
    logic [7:0] tx_data = 0;

    logic [1:0] parity_mode = 0;
    logic two_stop_bits = 0;

    logic tx_ready;
    logic tx_serial;
    logic tx_busy;
    logic tx_done;

    int completed_frames = 0;

    always #5 clk = ~clk;

    uart_baud_gen #(
        .CLK_FREQ_HZ(100_000_000),
        .BAUD_RATE(115_200),
        .OVERSAMPLE(16)
    ) baud_gen (
        .clk(clk),
        .rst_n(rst_n),
        .baud_tick(baud_tick),
        .os_tick(os_tick)
    );

    uart_tx_configurable dut (
        .clk(clk),
        .rst_n(rst_n),
        .baud_tick(baud_tick),
        .tx_valid(tx_valid),
        .tx_data(tx_data),
        .parity_mode(parity_mode),
        .two_stop_bits(two_stop_bits),
        .tx_ready(tx_ready),
        .tx_serial(tx_serial),
        .tx_busy(tx_busy),
        .tx_done(tx_done)
    );

    // Independent register transition monitor

    wire [14:0] observed = {
        dut.data_reg,
        dut.bit_index,
        dut.parity_reg,
        dut.parity_bit,
        dut.stop_reg
    };

    logic [14:0] previous;

    bit [14:0] rise_mask = '0;
    bit [14:0] fall_mask = '0;

    bit monitor_started = 0;

    always @(negedge clk) begin

        if (!rst_n) begin

            monitor_started = 0;

        end
        else begin

            if ($isunknown(observed))
                $fatal(1, "Unknown internal register value");

            if (monitor_started) begin

                rise_mask |= ~previous & observed;
                fall_mask |= previous & ~observed;

            end

            previous = observed;

            monitor_started = 1;

        end

    end

    task automatic send_frame(
        input logic [7:0] value,
        input logic [1:0] mode,
        input bit stops
    );

        @(negedge clk);

        if (tx_ready !== 1'b1 ||
            tx_busy !== 1'b0)
            $fatal(1, "TX not ready");

        tx_data = value;
        parity_mode = mode;
        two_stop_bits = stops;
        tx_valid = 1;

        @(posedge clk);
        #1;

        if (tx_busy !== 1'b1 ||
            tx_ready !== 1'b0)
            $fatal(1, "TX handshake failed");

        @(negedge clk);

        tx_valid = 0;

        wait (tx_done === 1'b1);

        @(negedge clk);
        #1;

        if (tx_serial !== 1'b1 ||
            tx_ready !== 1'b1 ||
            tx_busy !== 1'b0)
            $fatal(1, "TX completion failed");

        completed_frames++;

        $display(
            "FRAME COMPLETE: DATA=%02h PARITY=%0d STOPS=%0d",
            value, mode, stops+1
        );

    endtask

    initial begin

        $display("====================================");
        $display("CONFIGURABLE TX TOGGLE AUDIT");
        $display("====================================");

        repeat (5) @(negedge clk);
        #1;

        rst_n = 1;

        // Natural transitions only

        send_frame(8'h00, 2'b00, 0);
        send_frame(8'hFF, 2'b01, 1);
        send_frame(8'h01, 2'b10, 0);
        send_frame(8'h00, 2'b10, 1);
        send_frame(8'hFF, 2'b00, 0);
        send_frame(8'h01, 2'b01, 0);

        repeat (5) @(negedge clk);
        #1;

        $display("====================================");
        $display("INDEPENDENT TOGGLE AUDIT SUMMARY");
        $display("====================================");

        $display("Completed frames: %0d / 6",
                 completed_frames);

        $display("Rising mask : %04h", rise_mask);
        $display("Falling mask: %04h", fall_mask);

        $display("DATA REG RISE/FALL: %02h / %02h",
                 rise_mask[14:7], fall_mask[14:7]);

        $display("BIT INDEX RISE/FALL: %h / %h",
                 rise_mask[6:4], fall_mask[6:4]);

        $display("PARITY MODE RISE/FALL: %h / %h",
                 rise_mask[3:2], fall_mask[3:2]);

        $display("PARITY BIT RISE/FALL: %b / %b",
                 rise_mask[1], fall_mask[1]);

        $display("STOP REG RISE/FALL: %b / %b",
                 rise_mask[0], fall_mask[0]);

        $display("Rising transitions : %0d / 15",
                 $countones(rise_mask));

        $display("Falling transitions: %0d / 15",
                 $countones(fall_mask));

        $display("Total transitions  : %0d / 30",
                 $countones(rise_mask) +
                 $countones(fall_mask));

        if (rise_mask === 15'h7FFF &&
            fall_mask === 15'h7FFF &&
            completed_frames == 6)

            $display("CONFIGURABLE TX TOGGLE AUDIT: PASS");

        else

            $fatal(1, "CONFIGURABLE TX TOGGLE AUDIT: FAIL");

        $finish;

    end

    initial begin

        #2_000_000;

        $fatal(1, "TOGGLE AUDIT TIMEOUT");

    end

endmodule
