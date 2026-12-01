`timescale 1ns / 1ps

module uart_toggle_audit_tb;

    logic clk = 0;
    logic rst_n = 0;

    logic baud_tick, os_tick;

    logic tx_valid = 0;
    logic [7:0] tx_data = 0;

    logic tx_ready;
    logic tx_serial;
    logic tx_busy;
    logic tx_done;

    uart_baud_gen baud_gen (
        .clk(clk),
        .rst_n(rst_n),
        .baud_tick(baud_tick),
        .os_tick(os_tick)
    );

    uart_tx dut (
        .clk(clk),
        .rst_n(rst_n),
        .baud_tick(baud_tick),
        .tx_valid(tx_valid),
        .tx_data(tx_data),
        .tx_ready(tx_ready),
        .tx_serial(tx_serial),
        .tx_busy(tx_busy),
        .tx_done(tx_done)
    );

    always #5 clk = ~clk;

    logic [7:0] prev_data;
    logic [2:0] prev_index;
    logic [3:0] prev_os;
    logic [26:0] prev_acc;
    logic [27:0] prev_sum;

    bit [7:0] data_rise = 0;
    bit [7:0] data_fall = 0;

    bit [2:0] index_rise = 0;
    bit [2:0] index_fall = 0;

    bit [3:0] os_rise = 0;
    bit [3:0] os_fall = 0;

    bit [26:0] acc_rise = 0;
    bit [26:0] acc_fall = 0;

    bit [27:0] sum_rise = 0;
    bit [27:0] sum_fall = 0;

    bit monitor_started = 0;

    // Observe actual RTL transitions independently
    always @(negedge clk) begin

        if (!rst_n) begin
            monitor_started = 0;
        end
        else begin

            if (monitor_started) begin

                data_rise |= ~prev_data & dut.data_reg;
                data_fall |= prev_data & ~dut.data_reg;

                index_rise |= ~prev_index & dut.bit_index;
                index_fall |= prev_index & ~dut.bit_index;

                os_rise |= ~prev_os & baud_gen.os_count;
                os_fall |= prev_os & ~baud_gen.os_count;

                acc_rise |= ~prev_acc & baud_gen.phase_acc;
                acc_fall |= prev_acc & ~baud_gen.phase_acc;

                sum_rise |= ~prev_sum & baud_gen.phase_sum;
                sum_fall |= prev_sum & ~baud_gen.phase_sum;

            end

            prev_data = dut.data_reg;
            prev_index = dut.bit_index;

            prev_os = baud_gen.os_count;
            prev_acc = baud_gen.phase_acc;
            prev_sum = baud_gen.phase_sum;

            monitor_started = 1;

        end

    end

    task automatic send_byte(input logic [7:0] value);

        @(negedge clk);
        wait (tx_ready === 1'b1);

        @(negedge clk);

        tx_data = value;
        tx_valid = 1;

        @(negedge clk);
        tx_valid = 0;

        wait (tx_done === 1'b1);

        @(negedge clk);

    endtask

    initial begin

        $display("========================================");
        $display("INDEPENDENT RTL TOGGLE AUDIT");
        $display("========================================");

        repeat (5) @(negedge clk);

        #1;
        rst_n = 1;

        send_byte(8'h00);
        send_byte(8'hFF);
        send_byte(8'h00);
        send_byte(8'hAA);
        send_byte(8'h55);
        send_byte(8'h00);

        repeat (20000) @(negedge clk);

        #1;

        $display("SIGNAL       RISING MASK      FALLING MASK");

        $display("data_reg     %02h               %02h",
                 data_rise, data_fall);

        $display("bit_index    %01h                %01h",
                 index_rise, index_fall);

        $display("os_count     %01h                %01h",
                 os_rise, os_fall);

        $display("phase_acc    %07h          %07h",
                 acc_rise, acc_fall);

        $display("phase_sum    %07h          %07h",
                 sum_rise, sum_fall);

        $display("----------------------------------------");

        $display("DATA_REG TRANSITIONS: %0d / 16",
            $countones(data_rise) +
            $countones(data_fall));

        $display("BIT_INDEX TRANSITIONS: %0d / 6",
            $countones(index_rise) +
            $countones(index_fall));

        $display("OS_COUNT TRANSITIONS: %0d / 8",
            $countones(os_rise) +
            $countones(os_fall));

        $display("PHASE_ACC TRANSITIONS: %0d / 54",
            $countones(acc_rise) +
            $countones(acc_fall));

        $display("PHASE_SUM TRANSITIONS: %0d / 56",
            $countones(sum_rise) +
            $countones(sum_fall));

        if (data_rise == 8'hFF &&
            data_fall == 8'hFF &&
            index_rise == 3'h7 &&
            index_fall == 3'h7 &&
            os_rise == 4'hF &&
            os_fall == 4'hF &&
            acc_rise == 27'h7FFFF00 &&
            acc_fall == 27'h7FFFF00 &&
            sum_rise == 28'h7FFFF00 &&
            sum_fall == 28'h7FFFF00)

            $display("INDEPENDENT TOGGLE AUDIT: PASS");

        else
            $fatal(1, "INDEPENDENT TOGGLE AUDIT: FAIL");

        $finish;

    end

    initial begin
        #10_000_000;
        $fatal(1, "AUDIT TIMEOUT");
    end

endmodule
