`timescale 1ns/1ps

module uart_boolean_demo_tb;

    reg clk = 0;
    always #5 clk = ~clk;

    reg [0:0] btn = 1;
    reg [4:0] sw = 0;
    reg UART_rxd = 1;

    wire UART_txd;
    wire [3:0] led;

    integer verified = 0;
    integer formats = 0;

    uart_boolean_demo dut (
        .clk(clk),
        .btn(btn),
        .sw(sw),
        .UART_rxd(UART_rxd),
        .UART_txd(UART_txd),
        .led(led)
    );

    function automatic real bit_period(input int rate);
        bit_period = 1.0e9/rate;
    endfunction

    task automatic send_frame(
        input byte unsigned data,
        input int rate,
        input int parity_mode,
        input int stops
    );

        real t;
        t = bit_period(rate);

        UART_rxd = 0;
        #(t);

        for (int i=0;i<8;i++) begin
            UART_rxd = data[i];
            #(t);
        end

        if (parity_mode != 0) begin

            UART_rxd = (parity_mode == 1) ?
                       (^data) : (~^data);

            #(t);

        end

        UART_rxd = 1;
        #(t*stops);

    endtask

    task automatic receive_frame(
        input byte unsigned data,
        input int rate,
        input int parity_mode,
        input int stops
    );

        real t;
        reg [7:0] got;

        t = bit_period(rate);

        @(negedge UART_txd);

        #(t/2);

        if (UART_txd !== 0)
            $fatal(1,"Invalid start bit");

        for (int i=0;i<8;i++) begin
            #(t);
            got[i] = UART_txd;
        end

        if (parity_mode != 0) begin
            #(t);
            if (UART_txd !==
                ((parity_mode==1)?(^data):(~^data)))
                $fatal(1,"Invalid parity");
        end

        repeat(stops) begin
            #(t);
            if (UART_txd !== 1)
                $fatal(1,"Invalid stop bit");
        end

        if (got !== data)
            $fatal(1,"Echo mismatch expected=%02h got=%02h",
                   data,got);

    endtask

    task automatic test_mode(
        input int mode,
        input int rate,
        input int parity_mode,
        input int stops
    );

        reg [7:0] samples [0:7];

        samples[0]=8'h00;
        samples[1]=8'hFF;
        samples[2]=8'hA5;
        samples[3]=8'h5A;
        samples[4]=8'h01;
        samples[5]=8'h80;
        samples[6]=8'h7E;
        samples[7]=8'hC3;

        btn = 1;
        UART_rxd = 1;

        sw = {1'(stops-1),
              2'(parity_mode),
              2'(mode)};

        #2000;
        btn = 0;

        wait(led[0] === 1'b1);

        #(2*bit_period(rate));

        for (int i=0;i<8;i++) begin

            fork
                send_frame(
                    samples[i],rate,parity_mode,stops
                );

                receive_frame(
                    samples[i],rate,parity_mode,stops
                );
            join

            #(2*bit_period(rate));

            if (led[2] !== 0)
                $fatal(1,"Board error LED asserted");

            verified++;

        end

        formats++;

        $display(
            "BOARD_FORMAT_PASS mode=%0d baud=%0d parity=%0d stops=%0d",
            mode,rate,parity_mode,stops
        );

    endtask

    initial begin

        #1000;

        for (int p=0;p<3;p++)
            for (int s=1;s<=2;s++) begin

                test_mode(0,115200,p,s);
                test_mode(1,9600,p,s);
                test_mode(2,230400,p,s);
                test_mode(3,1000000,p,s);

            end

        if (formats != 24 || verified != 192)
            $fatal(1,"Coverage count incorrect");

        $display(
            "BOARD_DEMO_SIM: 24/24 FORMATS, 192/192 BYTES PASS"
        );

        $finish;

    end

    initial begin
        #250ms;
        $fatal(1,"BOARD TEST TIMEOUT");
    end

endmodule
