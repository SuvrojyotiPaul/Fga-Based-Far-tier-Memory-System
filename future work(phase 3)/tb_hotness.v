`timescale 1ns/1ps

module tb_hotness;

    // ----------------------------
    // Parameters for a small test
    // ----------------------------
    localparam NUM_PAGES    = 8;
    localparam PAGEID_BITS  = 3;   // 2^3 = 8
    localparam COUNTER_BITS = 8;
 
    // ----------------------------
    // DUT signals
    // ----------------------------
    // The TB drives requests into the DUT and watches for the one-cycle
    // GET_COLD response pulse.
    reg clk;
    reg rst;

    reg                    touch_valid;
    reg [PAGEID_BITS-1:0]  touch_page_id;

    reg                    cold_req_valid;
    wire                   busy;
    wire                   cold_resp_valid;
    wire [PAGEID_BITS-1:0] cold_page_id;

    // ----------------------------
    // Instantiate DUT
    // ----------------------------
    hotness_table #(
        .NUM_PAGES(NUM_PAGES),
        .PAGEID_BITS(PAGEID_BITS),
        .COUNTER_BITS(COUNTER_BITS)
    ) dut (
        .clk(clk),
        .rst(rst),
        .touch_valid(touch_valid),
        .touch_page_id(touch_page_id),
        .cold_req_valid(cold_req_valid),
        .busy(busy),
        .cold_resp_valid(cold_resp_valid),
        .cold_page_id(cold_page_id)
    );

    // ----------------------------
    // Clock generation
    // ----------------------------
    // Free-running simulation clock.
    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;   // 10 ns period
    end

    // ----------------------------
    // Task: send one TOUCH
    // ----------------------------
    // Drives touch_valid for exactly one cycle. Because the DUT samples on the
    // rising edge, the requested page is presented for one full cycle.
    task do_touch;
        input [PAGEID_BITS-1:0] page;
        begin
            @(posedge clk);
            touch_valid   <= 1'b1;
            touch_page_id <= page;

            @(posedge clk);
            touch_valid   <= 1'b0;
            touch_page_id <= {PAGEID_BITS{1'b0}};
        end
    endtask

    // ----------------------------
    // Task: request cold page
    // ----------------------------
    // Issues a one-cycle GET_COLD command, then blocks until the DUT finishes
    // scanning the table and raises cold_resp_valid.
    task do_get_cold;
        begin
            @(posedge clk);
            cold_req_valid <= 1'b1;

            @(posedge clk);
            cold_req_valid <= 1'b0;

            wait(cold_resp_valid == 1'b1);
            $display("[%0t] GET_COLD response: cold_page_id = %0d", $time, cold_page_id);
        end
    endtask

    // ----------------------------
    // Optional: initialize DUT memory for simulation
    // because hotness_table does not clear hotness[] on reset
    // ----------------------------
    // Directly seeding DUT internals is fine for a simple simulation-only TB.
    // It guarantees deterministic startup contents before any TOUCH activity.
    integer i;
    initial begin
        for (i = 0; i < NUM_PAGES; i = i + 1) begin
            dut.hotness[i] = 0;
        end
    end

    // ----------------------------
    // Test sequence
    // ----------------------------
    initial begin
        $display("=== Starting hotness_table testbench ===");

        // initial values
        // Keep all stimulus idle while reset is asserted.
        rst            = 1'b1;
        touch_valid    = 1'b0;
        touch_page_id  = {PAGEID_BITS{1'b0}};
        cold_req_valid = 1'b0;

        // hold reset for a few cycles
        repeat (3) @(posedge clk);
        rst = 1'b0;

        $display("[%0t] Reset released", $time);

        // ----------------------------------------
        // Create a usage pattern
        // This intentionally leaves several pages untouched so we can verify
        // the DUT's tie-break rule during GET_COLD.
        // page 3 touched 5 times
        // page 1 touched 2 times
        // page 6 touched 1 time
        // pages 0,2,4,5,7 remain at 0
        // ----------------------------------------
        repeat (5) do_touch(3);
        repeat (2) do_touch(1);
        repeat (1) do_touch(6);

        $display("[%0t] Touch sequence complete", $time);
        $display("hotness[0]=%0d", dut.hotness[0]);
        $display("hotness[1]=%0d", dut.hotness[1]);
        $display("hotness[2]=%0d", dut.hotness[2]);
        $display("hotness[3]=%0d", dut.hotness[3]);
        $display("hotness[4]=%0d", dut.hotness[4]);
        $display("hotness[5]=%0d", dut.hotness[5]);
        $display("hotness[6]=%0d", dut.hotness[6]);
        $display("hotness[7]=%0d", dut.hotness[7]);

        // ----------------------------------------
        // Ask for cold page
        // ----------------------------------------
        // Expected result is page 0 because it is the first page encountered
        // by the scan with the minimum hotness value of zero.
        do_get_cold();

        // Since multiple pages are tied at 0, the DUT will return
        // the first minimum it finds, which should be page 0.
        if (cold_page_id == 0)
            $display("[%0t] PASS: expected cold page 0", $time);
        else
            $display("[%0t] FAIL: expected cold page 0, got %0d", $time, cold_page_id);

        // ----------------------------------------
        // Touch page 0 once, then ask again
        // Now page 2 should be the next first zero-count page
        // ----------------------------------------
        // After page 0 is no longer at zero, page 2 becomes the earliest page
        // in scan order that still has the minimum hotness.
        do_touch(0);
        do_get_cold();

        if (cold_page_id == 2)
            $display("[%0t] PASS: expected cold page 2", $time);
        else
            $display("[%0t] FAIL: expected cold page 2, got %0d", $time, cold_page_id);

        $display("=== Testbench complete ===");
        #20;
        $finish;
    end

endmodule
