// hotness_table.v
// Phase 3 "Hotness Tracker" (Verilog-2001)
// - TOUCH(page_id): hotness[page_id]++ (saturating)
// - GET_COLD: returns page_id with minimum hotness counter
//
// Notes:
// - For simplicity, this version does NOT clear the hotness table on reset.
//   In real hardware you may want an init-clear FSM or a separate command to clear.
// - TOUCH while scanning is allowed; results are approximate (fine for Phase 3).

`timescale 1ns/1ps

module hotness_table #(
    parameter integer NUM_PAGES    = 1024,
    parameter integer PAGEID_BITS  = 10,   // must satisfy: 2^PAGEID_BITS >= NUM_PAGES
    parameter integer COUNTER_BITS = 8
)(
    input  wire                     clk,
    input  wire                     rst,   // synchronous reset

    // TOUCH interface
    input  wire                     touch_valid,
    input  wire [PAGEID_BITS-1:0]   touch_page_id,

    // GET_COLD request interface
    input  wire                     cold_req_valid,
    output wire                     busy,

    // GET_COLD response
    output reg                      cold_resp_valid,
    output reg  [PAGEID_BITS-1:0]   cold_page_id
);

    // ----------------------------
    // Hotness counters (BRAM-style)
    // ----------------------------
    // One counter per page. This is modeled as a register array in simulation,
    reg [COUNTER_BITS-1:0] hotness [0:NUM_PAGES-1];

    // Saturating increment function (Verilog-2001 style)
    // Once a page reaches the maximum count, further TOUCH operations leave it
    // pinned at max instead of wrapping back to zero.
    function [COUNTER_BITS-1:0] sat_inc;
        input [COUNTER_BITS-1:0] v;
        begin
            if (v == {COUNTER_BITS{1'b1}})
                sat_inc = v;
            else
                sat_inc = v + {{(COUNTER_BITS-1){1'b0}}, 1'b1};
        end
    endfunction

    // TOUCH update
    // TOUCH is independent of the cold-page scan. A touch can happen while a
    // scan is in progress, so GET_COLD is effectively a best-effort snapshot.
    always @(posedge clk) begin
        if (rst) begin
            // No table clear here (optional)
        end else begin
            if (touch_valid) begin
                // Ignore out-of-range IDs when NUM_PAGES is not an exact power
                // of two but PAGEID_BITS still allows extra encodings.
                if (touch_page_id < NUM_PAGES)
                    hotness[touch_page_id] <= sat_inc(hotness[touch_page_id]);
            end
        end
    end

    // ----------------------------
    // Cold-page scan FSM
    // ----------------------------
    localparam [1:0] S_IDLE = 2'd0;
    localparam [1:0] S_SCAN = 2'd1;
    localparam [1:0] S_DONE = 2'd2;

    reg [1:0] state;

    // scan_idx walks through every page entry during GET_COLD.
    reg [PAGEID_BITS-1:0] scan_idx;
    // best_val / best_id track the lowest hotness seen so far.
    reg [COUNTER_BITS-1:0] best_val;
    reg [PAGEID_BITS-1:0] best_id;

    // busy stays high from the cycle after request acceptance until the
    // response pulse is produced.
    assign busy = (state != S_IDLE);

    always @(posedge clk) begin
        if (rst) begin
            state           <= S_IDLE;
            scan_idx        <= {PAGEID_BITS{1'b0}};
            best_val        <= {COUNTER_BITS{1'b1}};
            best_id         <= {PAGEID_BITS{1'b0}};
            cold_resp_valid <= 1'b0;
            cold_page_id    <= {PAGEID_BITS{1'b0}};
        end else begin
            // default: one-cycle pulse when done
            cold_resp_valid <= 1'b0;

            case (state)
                S_IDLE: begin
                    if (cold_req_valid) begin
                        // Seed the search so any real counter value can win on
                        // the first compare.
                        scan_idx <= {PAGEID_BITS{1'b0}};
                        best_val <= {COUNTER_BITS{1'b1}};
                        best_id  <= {PAGEID_BITS{1'b0}};
                        state    <= S_SCAN;
                    end
                end

                S_SCAN: begin
                    // Compare current entry against best so far
                    // Guard in case NUM_PAGES isn't a power of 2
                    if (scan_idx < NUM_PAGES) begin
                        // Strictly less-than means ties keep the first page ID
                        // encountered, giving deterministic "lowest index wins"
                        // behavior for equal hotness values.
                        if (hotness[scan_idx] < best_val) begin
                            best_val <= hotness[scan_idx];
                            best_id  <= scan_idx;
                        end
                    end

                    // Advance scan index
                    // When the last valid page has been checked, move to DONE
                    // so the winning page ID can be reported on the next cycle.
                    if (scan_idx == (NUM_PAGES-1)) begin
                        state <= S_DONE;
                    end else begin
                        scan_idx <= scan_idx + {{(PAGEID_BITS-1){1'b0}}, 1'b1};
                    end
                end

                S_DONE: begin
                    // Response is a one-cycle pulse. Downstream logic should
                    // sample cold_page_id when cold_resp_valid is asserted.
                    cold_page_id    <= best_id;
                    cold_resp_valid <= 1'b1;
                    state           <= S_IDLE;
                end

                default: begin
                    state <= S_IDLE;
                end
            endcase
        end
    end

endmodule
