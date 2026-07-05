`timescale 1ns/1ps

module uart_tb;

    // Small divisor so simulation runs fast: 10 clock cycles per bit
    localparam CLK_FREQ  = 1000000;
    localparam BAUD_RATE = 100000;   // CLKS_PER_BIT = 10
    localparam CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    localparam FRAME_CYCLES = CLKS_PER_BIT * 10;      // start+8data+stop
    localparam CYCLES_PER_BYTE = FRAME_CYCLES + 20;   // with margin/gap

    reg clk = 0;
    reg rst = 1;

    reg        tx_start = 0;
    reg  [7:0] tx_data   = 0;
    wire       tx_line;
    wire       tx_busy;

    wire [7:0] rx_data;
    wire       rx_done;

    integer pass_count = 0;
    integer fail_count = 0;
    integer i;

    // 10 ns clock period
    always #5 clk = ~clk;

    uart_tx #(.CLK_FREQ(CLK_FREQ), .BAUD_RATE(BAUD_RATE)) TX (
        .clk(clk), .rst(rst),
        .tx_start(tx_start), .tx_data(tx_data),
        .tx(tx_line), .tx_busy(tx_busy)
    );

    uart_rx #(.CLK_FREQ(CLK_FREQ), .BAUD_RATE(BAUD_RATE)) RX (
        .clk(clk), .rst(rst),
        .rx(tx_line),
        .rx_data(rx_data), .rx_done(rx_done)
    );

    // ------------------------------------------------------------
    // Basic send + check, with a comfortable gap after each byte.
    // Used for the directed edge-case tests.
    // ------------------------------------------------------------
    task send_and_check(input [7:0] data, input [127:0] label);
        begin
            @(negedge clk);
            tx_data  = data;
            tx_start = 1;
            @(negedge clk);
            tx_start = 0;

            repeat (CYCLES_PER_BYTE) @(posedge clk);

            if (rx_data !== data) begin
                $display("FAIL [%0s]: sent 0x%0h but received 0x%0h", label, data, rx_data);
                fail_count = fail_count + 1;
            end else begin
                $display("PASS [%0s]: sent 0x%0h and correctly received 0x%0h", label, data, rx_data);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // ------------------------------------------------------------
    // Sends a byte and returns control almost immediately after
    // the frame finishes (minimal gap) -- used for back-to-back
    // stress testing. Checking is done separately by the caller
    // once rx_done has had a chance to fire.
    // ------------------------------------------------------------
    task send_immediate(input [7:0] data);
        begin
            @(negedge clk);
            tx_data  = data;
            tx_start = 1;
            @(negedge clk);
            tx_start = 0;
            // wait exactly one frame, no extra idle gap
            repeat (FRAME_CYCLES) @(posedge clk);
        end
    endtask

    integer seed = 42;
    reg [7:0] rand_byte;

    initial begin
        $dumpfile("uart_tb.vcd");
        $dumpvars(0, uart_tb);

        rst = 1;
        repeat (5) @(posedge clk);
        rst = 0;
        repeat (5) @(posedge clk);

        // ------------------------------------------------------
        // 1) Directed edge-case bit patterns
        //    Chosen to exercise every single bit line individually
        //    plus classic all-0 / all-1 / alternating patterns.
        // ------------------------------------------------------
        $display("\n--- Edge Case: Bit Patterns ---");
        send_and_check(8'h00, "all_zeros");
        send_and_check(8'hFF, "all_ones");
        send_and_check(8'h01, "bit0_only");
        send_and_check(8'h80, "bit7_only");
        send_and_check(8'hAA, "alternating_10101010");
        send_and_check(8'h55, "alternating_01010101");

        // ------------------------------------------------------
        // 2) Back-to-back transmission, no idle gap between bytes.
        //    This checks that the receiver correctly re-syncs to a
        //    new start bit immediately after the previous stop bit,
        //    with no dead time in between -- a common real bug spot.
        // ------------------------------------------------------
        $display("\n--- Back-to-Back Transmission (no gap) ---");
        send_immediate(8'h11);
        // check first byte before next one overwrites rx_data
        if (rx_data !== 8'h11) begin
            $display("FAIL [back_to_back_1]: expected 0x11, got 0x%0h", rx_data);
            fail_count = fail_count + 1;
        end else begin
            $display("PASS [back_to_back_1]: correctly received 0x11");
            pass_count = pass_count + 1;
        end

        send_immediate(8'h22);
        if (rx_data !== 8'h22) begin
            $display("FAIL [back_to_back_2]: expected 0x22, got 0x%0h", rx_data);
            fail_count = fail_count + 1;
        end else begin
            $display("PASS [back_to_back_2]: correctly received 0x22");
            pass_count = pass_count + 1;
        end

        send_immediate(8'h33);
        if (rx_data !== 8'h33) begin
            $display("FAIL [back_to_back_3]: expected 0x33, got 0x%0h", rx_data);
            fail_count = fail_count + 1;
        end else begin
            $display("PASS [back_to_back_3]: correctly received 0x33");
            pass_count = pass_count + 1;
        end

        repeat (20) @(posedge clk);   // settle before next section

        // ------------------------------------------------------
        // 3) Randomized stress test: 20 random bytes.
        //    A fixed seed keeps the test reproducible.
        // ------------------------------------------------------
        $display("\n--- Randomized Stress Test (20 bytes) ---");
        for (i = 0; i < 20; i = i + 1) begin
            rand_byte = $random(seed);
            send_and_check(rand_byte, "random");
        end

        // ------------------------------------------------------
        // 4) Robustness check: pulse tx_start again WHILE a
        //    transmission is already in progress (tx_busy = 1).
        //    A correct design must ignore this and finish sending
        //    the original byte untouched.
        // ------------------------------------------------------
        $display("\n--- Robustness: tx_start ignored while busy ---");
        @(negedge clk);
        tx_data  = 8'h5A;
        tx_start = 1;
        @(negedge clk);
        tx_start = 0;

       
        repeat (CLKS_PER_BIT * 2) @(posedge clk);
        @(negedge clk);
        tx_data  = 8'hC3;     // different byte -- should be ignored
        tx_start = 1;
        @(negedge clk);
        tx_start = 0;

        repeat (CYCLES_PER_BYTE) @(posedge clk);

        if (rx_data !== 8'h5A) begin
            $display("FAIL [busy_protection]: expected original byte 0x5A, got 0x%0h (tx_start was likely not ignored while busy)", rx_data);
            fail_count = fail_count + 1;
        end else begin
            $display("PASS [busy_protection]: tx_start correctly ignored while busy, received 0x5A as expected");
            pass_count = pass_count + 1;
        end

       
        // Summary
        
        $display("\n============================================");
        $display("TOTAL: %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count == 0)
            $display("ALL TESTS PASSED");
        else
            $display("SOME TESTS FAILED -- see log above");
        $display("============================================");

        $finish;
    end

endmodule
