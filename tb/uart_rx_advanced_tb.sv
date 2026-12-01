`timescale 1ns / 1ps

module uart_rx_advanced_tb;

    localparam realtime BIT_NS = 1.0e9 / 115200;

    logic clk = 0;
    logic rst_n = 0;

    logic baud_tick, os_tick;
    logic rx_serial = 1;
    logic rx_ready = 1;

    logic [7:0] rx_data;
    logic rx_valid, rx_busy;
    logic framing_error;
    logic overrun_error;
    logic false_start;

    int fault_passed = 0;
    int fault_failed = 0;
    int received_count = 0;
    int error_count = 0;

    logic [7:0] last_data;

    uart_baud_gen baud_gen (
        .clk(clk),
        .rst_n(rst_n),
        .baud_tick(baud_tick),
        .os_tick(os_tick)
    );

    uart_rx dut (
        .clk(clk),
        .rst_n(rst_n),
        .os_tick(os_tick),
        .rx_serial(rx_serial),
        .rx_data(rx_data),
        .rx_valid(rx_valid),
        .rx_ready(rx_ready),
        .rx_busy(rx_busy),
        .framing_error(framing_error),
        .overrun_error(overrun_error),
        .false_start(false_start)
    );

    always #5 clk = ~clk;

    // Independent 21-bit internal toggle monitor

    wire [20:0] observed = {
        dut.rx_meta,
        dut.rx_sync,
        dut.sample_count,
        dut.bit_index,
        dut.vote_count,
        dut.shift_reg,
        dut.majority_bit,
        dut.center_sample
    };

    logic [20:0] previous;

    bit [20:0] rise_mask = '0;
    bit [20:0] fall_mask = '0;

    bit monitor_started = 0;
    bit monitor_enable = 1;

    always @(negedge clk) begin

        if (!rst_n || !monitor_enable) begin
            monitor_started = 0;
        end
        else begin

            if ($isunknown(observed))
                $fatal(1, "Unknown RX internal signal");

            if (monitor_started) begin
                rise_mask |= ~previous & observed;
                fall_mask |= previous & ~observed;
            end

            previous = observed;
            monitor_started = 1;

        end

    end

    always @(posedge clk) begin

        if (rst_n) begin

            if (rx_valid && rx_ready) begin
                received_count++;
                last_data = rx_data;
            end

            if (framing_error ||
                overrun_error ||
                false_start)
                error_count++;

        end

    end

    // Independent UART serial stimulus

    task automatic send_byte(
        input logic [7:0] value
    );

        int before_count;
        int before_errors;

        before_count = received_count;
        before_errors = error_count;

        #37;

        rx_serial = 0;
        #(BIT_NS);

        for (int i = 0; i < 8; i++) begin
            rx_serial = value[i];
            #(BIT_NS);
        end

        rx_serial = 1;
        #(BIT_NS);

        repeat (5) @(negedge clk);
        #1;

        if (received_count != before_count + 1 ||
            last_data !== value ||
            error_count != before_errors)
            $fatal(1, "RX DATA CHECK FAILED: %02h", value);

        $display("RX DATA CHECK PASS: %02h", value);

    endtask

    // Controlled illegal-state injection

    task automatic inject_fault(
        input logic [2:0] illegal_state
    );

        int before_count;
        int before_errors;

        @(negedge clk);
        #1;

        before_count = received_count;
        before_errors = error_count;

        if (dut.state !== 3'b000 ||
            rx_busy !== 1'b0 ||
            rx_valid !== 1'b0 ||
            dut.rx_sync !== 1'b1)
            $fatal(1, "FAULT PRECONDITION FAILED");

        force dut.sample_count = 4'hF;
        force dut.bit_index = 3'h7;
        force dut.vote_count = 2'h3;
        force dut.shift_reg = 8'hFF;

        case (illegal_state)
            3'b101: force dut.state = 3'b101;
            3'b110: force dut.state = 3'b110;
            3'b111: force dut.state = 3'b111;
            default: $fatal(1, "Invalid fault request");
        endcase

        #1;

        release dut.state;
        release dut.sample_count;
        release dut.bit_index;
        release dut.vote_count;
        release dut.shift_reg;

        #1;

        if (dut.state !== illegal_state ||
            dut.sample_count !== 4'hF ||
            dut.bit_index !== 3'h7 ||
            dut.vote_count !== 2'h3 ||
            dut.shift_reg !== 8'hFF)
            $fatal(1, "FAULT INJECTION NOT RETAINED");

        // Verify default recovery on next clock

        @(posedge clk);
        @(negedge clk);

        if (dut.state === 3'b100 &&
            dut.sample_count === '0 &&
            dut.bit_index === '0 &&
            dut.vote_count === '0 &&
            dut.shift_reg === '0 &&
            rx_valid === 1'b0) begin

            @(posedge clk);
            @(negedge clk);

            if (dut.state === 3'b000 &&
                rx_busy === 1'b0 &&
                rx_valid === 1'b0 &&
                received_count == before_count &&
                error_count == before_errors) begin

                fault_passed++;

                $display(
                    "FSM FAULT %03b: RECOVERY PASS",
                    illegal_state
                );

            end
            else begin
                fault_failed++;
                $error("IDLE RECOVERY FAILED");
            end

        end
        else begin
            fault_failed++;
            $error("DEFAULT RECOVERY FAILED");
        end

    endtask

    initial begin

        $display("====================================");
        $display("UART RX ADVANCED VERIFICATION");
        $display("====================================");

        repeat (5) @(negedge clk);
        #1;
        rst_n = 1;

        #(BIT_NS);

        // Natural transitions only

        send_byte(8'h00);
        send_byte(8'hFF);
        send_byte(8'h00);
        send_byte(8'hAA);
        send_byte(8'h55);
        send_byte(8'h00);

        $display("RISING MASK  : %06h", rise_mask);
        $display("FALLING MASK : %06h", fall_mask);

        $display("RISING TRANSITIONS : %0d / 21",
                 $countones(rise_mask));

        $display("FALLING TRANSITIONS: %0d / 21",
                 $countones(fall_mask));

        $display("TOTAL TRANSITIONS  : %0d / 42",
                 $countones(rise_mask) +
                 $countones(fall_mask));

        if (rise_mask !== 21'h1FFFFF ||
            fall_mask !== 21'h1FFFFF)
            $fatal(1, "RX INDEPENDENT TOGGLE AUDIT FAIL");

        $display("RX INDEPENDENT TOGGLE AUDIT: PASS");

        // Forced transitions excluded from toggle audit

        monitor_enable = 0;

        inject_fault(3'b101);
        send_byte(8'hA5);

        inject_fault(3'b110);
        send_byte(8'hA5);

        inject_fault(3'b111);
        send_byte(8'hA5);

        $display("------------------------------------");
        $display("FSM recovery passed: %0d", fault_passed);
        $display("FSM recovery failed: %0d", fault_failed);
        $display("Received bytes     : %0d", received_count);
        $display("Unexpected errors  : %0d", error_count);

        if (fault_passed == 3 &&
            fault_failed == 0 &&
            received_count == 9 &&
            error_count == 0)
            $display("UART RX ADVANCED VERIFICATION: PASS");
        else
            $fatal(1, "UART RX ADVANCED VERIFICATION: FAIL");

        $finish;

    end

    initial begin
        #10_000_000;
        $fatal(1, "ADVANCED VERIFICATION TIMEOUT");
    end

endmodule
