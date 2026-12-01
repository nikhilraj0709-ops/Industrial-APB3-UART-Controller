`timescale 1ns / 1ps

module uart_baud_programmable_tb;

    localparam int CLK_FREQ_HZ = 100_000_000;
    localparam int MAX_BAUD = CLK_FREQ_HZ / 16;

    localparam int WINDOW = 100_000;

    logic clk = 0;
    logic rst_n = 0;

    always #5 clk = ~clk;

    logic cfg_valid = 0;
    logic [31:0] cfg_baud = 0;
    logic cfg_idle = 1;

    wire cfg_allowed;
    wire cfg_applied;
    wire cfg_rejected;

    wire [31:0] active_baud;

    wire baud_tick;
    wire os_tick;

    int checked_cycles = 0;
    int rate_checks = 0;
    int accepted_requests = 0;
    int rejected_requests = 0;

    uart_baud_programmable #(

        .CLK_FREQ_HZ(CLK_FREQ_HZ),
        .RESET_BAUD(115200)

    ) dut (

        .clk(clk),
        .rst_n(rst_n),

        .cfg_valid(cfg_valid),
        .cfg_baud(cfg_baud),
        .cfg_idle(cfg_idle),

        .cfg_allowed(cfg_allowed),
        .cfg_applied(cfg_applied),
        .cfg_rejected(cfg_rejected),

        .active_baud(active_baud),

        .baud_tick(baud_tick),
        .os_tick(os_tick)

    );

    // Valid atomic configuration update.

    task automatic configure(
        input logic [31:0] rate
    );

        cfg_valid = 1;
        cfg_baud = rate;
        cfg_idle = 1;

        #1;

        if (cfg_allowed !== 1'b1)
            $fatal(1,"VALID CONFIGURATION REJECTED");

        @(posedge clk);
        #1;

        if (cfg_applied !== 1'b1 ||
            cfg_rejected !== 1'b0 ||
            active_baud !== rate ||
            os_tick !== 1'b0 ||
            baud_tick !== 1'b0)

            $fatal(1,"ATOMIC UPDATE FAILED");

        accepted_requests++;

        @(negedge clk);

        cfg_valid = 0;

    endtask

    // Independent cumulative mathematical model.
    //
    // Expected oversample pulses:
    // floor(clock_cycles * baud * 16 / clock_freq)
    //
    // Expected baud pulses:
    // floor(clock_cycles * baud / clock_freq)

    task automatic measure(
        input logic [31:0] rate
    );

        longint unsigned expected_os;
        longint unsigned expected_baud;

        longint unsigned previous_os;
        longint unsigned previous_baud;

        bit expected_os_tick;
        bit expected_baud_tick;

        bit reject_expected;

        int measured_os;
        int measured_baud;

        previous_os = 0;
        previous_baud = 0;

        measured_os = 0;
        measured_baud = 0;

        for (int n=1; n<=WINDOW; n++) begin

            cfg_valid = 0;
            cfg_idle = 1;
            cfg_baud = rate;

            reject_expected = 0;

            // Zero baud must be rejected.

            if (n == 10) begin

                cfg_valid = 1;
                cfg_baud = 0;
                reject_expected = 1;

            end

            // Rate exceeding oversampling limit.

            if (n == 20) begin

                cfg_valid = 1;
                cfg_baud = MAX_BAUD + 1;
                reject_expected = 1;

            end

            // Valid rate requested during activity.

            if (n == 30) begin

                cfg_valid = 1;
                cfg_baud = 57600;
                cfg_idle = 0;
                reject_expected = 1;

            end

            expected_os =
                (64'd1 * n * rate * 16) /
                CLK_FREQ_HZ;

            expected_baud =
                (64'd1 * n * rate) /
                CLK_FREQ_HZ;

            expected_os_tick =
                expected_os != previous_os;

            expected_baud_tick =
                expected_baud != previous_baud;

            @(posedge clk);
            #1;

            if (active_baud !== rate)
                $fatal(1,"UNEXPECTED ACTIVE BAUD CHANGE");

            if (cfg_applied !== 1'b0)
                $fatal(1,"UNEXPECTED CONFIG UPDATE");

            if (cfg_rejected !== reject_expected)
                $fatal(1,"CONFIG REJECTION MISMATCH");

            if (reject_expected)
                rejected_requests++;

            if (os_tick !== expected_os_tick)
                $fatal(1,
                    "OS TICK MISMATCH rate=%0d cycle=%0d",
                    rate,n
                );

            if (baud_tick !== expected_baud_tick)
                $fatal(1,
                    "BAUD TICK MISMATCH rate=%0d cycle=%0d",
                    rate,n
                );

            if (os_tick)
                measured_os++;

            if (baud_tick)
                measured_baud++;

            previous_os = expected_os;
            previous_baud = expected_baud;

            checked_cycles++;

            @(negedge clk);

        end

        cfg_valid = 0;
        cfg_idle = 1;

        rate_checks++;

        $display(
            "RATE PASS: %0d baud | OS=%0d | BAUD=%0d",
            rate,measured_os,measured_baud
        );

    endtask

    initial begin

        repeat (5) @(negedge clk);

        if (active_baud !== 115200)
            $fatal(1,"RESET DEFAULT FAILURE");

        rst_n = 1;

        // Default operation.

        measure(115200);

        // Runtime rate changes.

        configure(9600);
        measure(9600);

        configure(57600);
        measure(57600);

        configure(1000000);
        measure(1000000);

        // Maximum supported rate.

        configure(MAX_BAUD);
        measure(MAX_BAUD);

        // Reset recovery.

        rst_n = 0;

        repeat (3) @(negedge clk);

        if (active_baud !== 115200 ||
            os_tick !== 0 ||
            baud_tick !== 0)

            $fatal(1,"RESET RECOVERY FAILURE");

        if (checked_cycles != 500000 ||
            rate_checks != 5 ||
            accepted_requests != 4 ||
            rejected_requests != 15)

            $fatal(1,"VERIFICATION COUNT MISMATCH");

        $display("====================================");
        $display("PROGRAMMABLE BAUD FINAL SUMMARY");

        $display("Rates verified: %0d / 5",rate_checks);

        $display("Checked cycles: %0d",checked_cycles);

        $display("Accepted updates: %0d",accepted_requests);

        $display("Rejected requests: %0d",rejected_requests);

        $display("Rejected request phase continuity: PASS");
        $display("Reset and recovery: PASS");

        $display("PROGRAMMABLE BAUD REGRESSION: PASS");

        $display("====================================");

        $finish;

    end

    initial begin

        #10000000;

        $fatal(1,"PROGRAMMABLE BAUD TIMEOUT");

    end

endmodule
