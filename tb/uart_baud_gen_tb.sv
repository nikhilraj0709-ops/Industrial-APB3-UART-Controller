`timescale 1ns / 1ps

module uart_baud_gen_tb;

    localparam int CLK_FREQ_HZ = 100_000_000;
    localparam int BAUD_RATE   = 115_200;
    localparam int OVERSAMPLE  = 16;
    localparam int TEST_CYCLES = 1_000_000;

    logic clk = 0;
    logic rst_n = 0;

    logic baud_tick;
    logic os_tick;

    int baud_count = 0;
    int os_count = 0;
    int cycle_count = 0;
    int errors = 0;

    int last_os_cycle = 0;
    int last_baud_cycle = 0;
    int os_since_baud = 0;
    int interval;

    logic prev_os_tick = 0;
    logic prev_baud_tick = 0;

    real measured_baud;
    real measured_os;

    uart_baud_gen #(
        .CLK_FREQ_HZ(CLK_FREQ_HZ),
        .BAUD_RATE(BAUD_RATE),
        .OVERSAMPLE(OVERSAMPLE)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .baud_tick(baud_tick),
        .os_tick(os_tick)
    );

    // 100 MHz clock
    always #5 clk = ~clk;

    initial begin

        $display("========================================");
        $display("UART BAUD GENERATOR VERIFICATION");
        $display("========================================");

        // TC_01: Reset functionality
        repeat (5) @(negedge clk);

        if (baud_tick !== 1'b0 ||
            os_tick !== 1'b0) begin
            errors++;
            $error("TC_01: RESET FAILED");
        end
        else
            $display("TC_01: RESET PASS");

        rst_n = 1;

        // Main measurement window
        repeat (TEST_CYCLES) begin

            @(negedge clk);
            cycle_count++;

            // TC_03: Tick pulse width
            if ((os_tick && prev_os_tick) ||
                (baud_tick && prev_baud_tick)) begin
                errors++;
                $error("TC_03: TICK WIDTH FAILED");
            end

            if (os_tick) begin

                os_count++;
                os_since_baud++;

                // TC_06: Oversampling interval
                interval = cycle_count - last_os_cycle;

                if (interval != 54 &&
                    interval != 55) begin
                    errors++;
                    $error("TC_06: OS INTERVAL = %0d",
                           interval);
                end

                last_os_cycle = cycle_count;
            end

            if (baud_tick) begin

                baud_count++;

                // TC_04: Oversampling ratio
                if (!os_tick ||
                    os_since_baud != OVERSAMPLE) begin
                    errors++;
                    $error("TC_04: OVERSAMPLING RATIO FAILED");
                end

                os_since_baud = 0;

                // TC_07: Baud tick interval
                interval = cycle_count - last_baud_cycle;

                if (interval != 868 &&
                    interval != 869) begin
                    errors++;
                    $error("TC_07: BAUD INTERVAL = %0d",
                           interval);
                end

                last_baud_cycle = cycle_count;
            end

            prev_os_tick = os_tick;
            prev_baud_tick = baud_tick;

        end

        // TC_02: Oversampling count
        if (os_count != 18432) begin
            errors++;
            $error("TC_02: INCORRECT OS COUNT");
        end

        // TC_05: Baud rate accuracy
        if (baud_count != 1152) begin
            errors++;
            $error("TC_05: INCORRECT BAUD COUNT");
        end

        measured_baud =
            real'(baud_count) * CLK_FREQ_HZ / TEST_CYCLES;

        measured_os =
            real'(os_count) * CLK_FREQ_HZ / TEST_CYCLES;

        $display("----------------------------------------");
        $display("Clock cycles     : %0d", cycle_count);
        $display("Baud ticks       : %0d", baud_count);
        $display("Oversample ticks : %0d", os_count);
        $display("Measured baud    : %0.2f", measured_baud);
        $display("Measured OS freq : %0.2f Hz", measured_os);

        // TC_08: Reset during operation
        wait (os_tick == 1'b1);
        @(negedge clk);
        rst_n = 0;

        repeat (3) @(negedge clk);

        if (baud_tick !== 1'b0 ||
            os_tick !== 1'b0) begin
            errors++;
            $error("TC_08: MID-OPERATION RESET FAILED");
        end
        else
            $display("TC_08: MID-OPERATION RESET PASS");

        $display("----------------------------------------");
        $display("TOTAL ERRORS: %0d", errors);

        if (errors == 0)
            $display("FINAL RESULT: ALL TESTS PASSED");
        else
            $fatal(1, "FINAL RESULT: TEST FAILED");

        $display("========================================");

        $finish;

    end

    // Watchdog timeout
    initial begin
        #20_000_000;
        $fatal(1, "SIMULATION TIMEOUT");
    end

endmodule
