`timescale 1ns/1ps
// All requests cross in order. At most 16 FIFO + 64 queue + 2 outstanding
// writes fit, so 8-bit modular counts cannot alias a full queue with empty.
module render_bridge (
    input logic clk, rst, mem_clk, mem_rst,
    input logic write_valid,
    output logic write_ready,
    input logic [21:0] address,
    input logic [32:0] data,
    output logic committed, drained, draw_allowed, draw_bank,
    input logic present_valid,
    output logic present_ready, present_pending, present_done,
    input logic [7:0] present_seq,
    output logic [255:0] counters,

    output logic mem_valid,
    input logic mem_ready, mem_commit, initialized, mem_bank,
    output logic [21:0] mem_address,
    output logic [32:0] mem_data,
    output logic swap_valid,
    input logic swap_ready, swap_done,
    output logic [7:0] swap_seq,
    input logic [255:0] mem_counters
);
    logic fifo_valid;
    logic [54:0] fifo_data;
    always_ff @(posedge mem_clk) begin
        if (mem_rst) mem_valid <= 0;
        else if (!mem_valid) begin
            mem_valid <= fifo_valid;
            {mem_address,mem_data} <= fifo_data;
        end else if (mem_ready) mem_valid <= 0;
    end

    async_fifo #(.WIDTH(55),.DEPTH(16)) requests (
        .write_clk(clk), .write_rst(rst), .write_valid, .write_ready,
        .write_data({address,data}), .write_level(),
        .read_clk(mem_clk), .read_rst(mem_rst), .read_valid(fifo_valid),
        .read_ready(!mem_valid), .read_data(fifo_data), .read_level()
    );

    logic [7:0] issued, retired, receipts, gray;
    (* async_reg="true" *) logic [7:0] gray_meta, gray_sync;
    (* async_reg="true" *) logic init_meta, init_sync, bank_meta;
    logic request, acknowledged, handled, ack_previous;
    logic [7:0] seq_hold;
    (* async_reg="true" *) logic req_meta, req_sync, ack_meta, ack_sync;
    logic [255:0] sample_hold;
    logic sample_toggle;
    (* async_reg="true" *) logic sample_meta, sample_sync;
    logic sample_seen;
    logic [4:0] divider;
    assign committed = (receipts ^ (receipts>>1)) != gray_sync;
    assign drained = issued==receipts;
    assign present_pending = request!=ack_sync;
    assign draw_allowed = init_sync && !present_pending;
    assign present_ready = draw_allowed && drained;

    always_ff @(posedge clk) begin
        if (rst) begin
            issued <= 0; receipts <= 0;
            request <= 0; ack_meta <= 0; ack_sync <= 0; ack_previous <= 0;
            init_meta <= 0; init_sync <= 0; present_done <= 0;
            gray_meta <= 0; gray_sync <= 0;
            bank_meta <= 0; draw_bank <= 0;
            sample_meta <= 0; sample_sync <= 0; sample_seen <= 0;
            counters <= 0;
        end else begin
            init_meta <= initialized; init_sync <= init_meta;
            bank_meta <= mem_bank; draw_bank <= bank_meta;
            ack_meta <= acknowledged; ack_sync <= ack_meta;
            ack_previous <= ack_sync;
            present_done <= ack_previous!=ack_sync;
            gray_meta <= gray; gray_sync <= gray_meta;
            if (write_valid && write_ready) issued <= issued+1'b1;
            if (committed) receipts <= receipts+1'b1;
            if (present_valid && present_ready) begin
                seq_hold <= present_seq;
                request <= ~request;
            end
            sample_meta <= sample_toggle;
            sample_sync <= sample_meta;
            sample_seen <= sample_sync;
            if (sample_seen!=sample_sync) counters <= sample_hold;
        end
    end

    always_ff @(posedge mem_clk) begin
        if (mem_rst) begin
            retired <= 0; gray <= 0;
            req_meta <= 0; req_sync <= 0; acknowledged <= 0; handled <= 0;
            swap_valid <= 0; divider <= 0; sample_toggle <= 0;
        end else begin
            if (mem_commit && initialized) retired <= retired+1'b1;
            gray <= retired ^ (retired>>1);
            req_meta <= request; req_sync <= req_meta;
            if (req_sync!=handled) begin
                handled <= req_sync;
                swap_valid <= 1;
                swap_seq <= seq_hold;
            end else if (swap_ready) swap_valid <= 0;
            if (swap_done) acknowledged <= handled;
            // The PLL ratio is fixed at 2:1. Hold for 16 render clocks.
            divider <= divider+1'b1;
            if (divider==31) begin
                sample_hold <= mem_counters;
                sample_toggle <= ~sample_toggle;
            end
        end
    end
endmodule
