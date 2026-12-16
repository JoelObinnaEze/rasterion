`timescale 1ns/1ps
module tiled_renderer (
    input logic clk, rst, draw_bank, legacy_write,
    input logic command_valid,
    input command_pkg::command_t cmd,
    output logic command_ready, opened, busy, poisoned,
    output logic [7:0] error_code, executed_seq, completed_seq,
    output logic write_valid,
    input logic write_ready, committed, drained,
    output logic [21:0] address,
    output logic [31:0] data,
    output logic present_valid,
    input logic present_ready, present_done,
    output logic [7:0] present_seq,
    output logic [127:0] last_frame,
    output logic [31:0] presentation_delay
);
    import command_pkg::*;
    import raster_pkg::*;
    typedef enum logic [4:0] {
        WAIT_CMD, CLEAR_BINS, SETUP_WAIT, BIN_READ, BIN_WRITE,
        FETCH, CHOOSE, CLEAR_TILE, BIT_TEST, LOAD, INIT_PLANE, OFFSET_X, OFFSET_Y,
        SAMPLE, FLUSH, LOW, HIGH, PACK, SEND, ADVANCE, DRAIN, PRESENT, SWAP
    } state_t;
    state_t state;
    logic [15:0] clear_color, prev0, prev1;
    logic [1:0] metadata_valid;
    logic full, bank, occupied;
    logic [6:0] num_tri;
    logic [10:0] index;
    logic [5:0] tx,ty,ix,iy;
    logic [7:0] pos;
    logic [63:0] mask, insert_bit;
    logic [5:0] id;
    logic setup_start, setup_done, visible;
    logic [5:0] x0,y0,x1,y1;
    plane_t setup_plane, p;
    logic [31:0] cycles, payload, timestamp, final_cycles;
    logic [15:0] resolved, input_bytes;
    assign command_ready = state==WAIT_CMD;
    assign busy = !command_ready;
    assign setup_start = command_valid && command_ready && opened && !poisoned &&
                         cmd.opcode==OP_TRIANGLE && num_tri<64;
    triangle_setup setup (.clk,.rst,.start(setup_start),.cmd,.done(setup_done),
        .visible,.left_tile(x0),.right_tile(x1),.top_tile(y0),.bottom_tile(y1),
        .plane(setup_plane));

    // Single-clock synchronous memories. Each RMW has a dedicated read cycle.
    logic [63:0] tile_masks [0:1199];
    logic [63:0] bin_q;
    logic [1:0] history [0:1199];
    logic [1:0] hist_q;
    logic [$bits(plane_t)-1:0] planes [0:63];
    logic [$bits(plane_t)-1:0] plane_q;
    always_ff @(posedge clk) begin
        bin_q <= tile_masks[index];
        hist_q <= history[index];
        if (state==CLEAR_BINS || state==BIN_WRITE)
            tile_masks[index] <= state==CLEAR_BINS ? 64'd0 : bin_q | insert_bit;
        // During resolve the selected bank is invalid. Publish at DRAIN only.
        if (state==CHOOSE)
            history[index] <= bank ? {|bin_q,hist_q[0]} : {hist_q[1],|bin_q};
        if (state==SETUP_WAIT && setup_done)
            planes[num_tri[5:0]-1'b1] <= setup_plane;
        plane_q <= planes[id];
    end

    // Scan one sample per cycle, then retire the previous sample against
    // synchronous RAM. FLUSH separates primitives, including 255 -> 0.
    logic signed [33:0] ea,eb,ec,ra,rb,rc;
    logic signed [63:0] z,rz;
    logic [32:0] tile [0:255];
    logic [32:0] old_pixel;
    logic hit;
    logic [7:0] prev_pos;
    logic [15:0] depth, lo;
    wire replace_pixel = hit && (!old_pixel[32] || depth<old_pixel[31:16]);
    always_ff @(posedge clk) begin
        old_pixel <= tile[pos];
        if (state==CLEAR_TILE || replace_pixel)
            tile[state==CLEAR_TILE ? pos : prev_pos] <= state==CLEAR_TILE ?
                {17'd0,clear_color} : {1'b1,depth,p.color};
        hit <= !rst && state==SAMPLE && !ea[33] && !eb[33] && !ec[33];
        prev_pos <= pos;
        depth <= z[63] ? 16'd0 : |z[62:28] ? 16'hffff : z[27:12];
    end

    assign present_valid = state==PRESENT;
    assign write_valid = state==SEND;
    wire [9:0] row_number = {ty,pos[7:4]};
    wire [21:0] row_base = {3'd0,row_number,9'd0}+{5'd0,row_number,7'd0};
    wire [21:0] pixel_offset = {12'd0,tx,pos[3:1],1'b0};
    logic sealed_frame;
    always_ff @(posedge clk) begin
        if (rst) begin
            state <= WAIT_CMD;
            opened <= 0;
            poisoned <= 0;
            sealed_frame <= 0;
            metadata_valid <= 0;
            timestamp <= 0;
            last_frame <= 0;
            presentation_delay <= 0;
            completed_seq <= 0;
            executed_seq <= 0;
            error_code <= 0;
            index <= 0;
        end else begin
            timestamp <= timestamp+1'b1;
            if (legacy_write) metadata_valid[draw_bank] <= 0;
            if (state==PRESENT || state==SWAP) cycles <= cycles+1'b1;
            if (sealed_frame) begin
                cycles <= cycles+1'b1;
                if (committed) begin
                    payload <= payload+4;
                    final_cycles <= cycles+1'b1;
                end
            end
            case (state)
                WAIT_CMD: if (command_valid) begin
                    executed_seq <= cmd.sequence_id;
                    error_code <= 0;
                    case (cmd.opcode)
                        OP_BEGIN_FRAME: if (opened || cmd.arg1[15:1]!=0) error_code <= 1;
                        else begin
                            bank <= draw_bank;
                            full <= cmd.arg1[0] || !metadata_valid[draw_bank] ||
                                    (draw_bank ? prev1 : prev0)!=cmd.arg0;
                            clear_color <= cmd.arg0;
                            opened <= 1;
                            num_tri <= 0;
                            insert_bit <= 1;
                            index <= 0;
                            input_bytes <= 8;
                            state <= CLEAR_BINS;
                        end
                        OP_TRIANGLE: if (!opened) error_code <= 1;
                        else if (num_tri==64) begin
                            error_code <= 2;
                            poisoned <= 1;
                        end else begin
                            num_tri <= num_tri+1'b1;
                            input_bytes <= input_bytes+16'd25;
                            state <= SETUP_WAIT;
                        end
                        OP_ABORT_FRAME: begin
                            if (!opened) error_code <= 1;
                            opened <= 0;
                            poisoned <= 0;
                        end
                        OP_END_FRAME: begin
                            opened <= 0;
                            poisoned <= 0;
                            if (!opened || poisoned) error_code <= poisoned ? 2 : 1;
                            else begin
                                sealed_frame <= 1;
                                metadata_valid[bank] <= 0;
                                present_seq <= cmd.sequence_id;
                                resolved <= 0;
                                input_bytes <= input_bytes+16'd5;
                                cycles <= 0;
                                payload <= 0;
                                tx <= 0; ty <= 0; index <= 0;
                                state <= FETCH;
                            end
                        end
                        default: error_code <= 3;
                    endcase
                end
                CLEAR_BINS: if (index==1199) state <= WAIT_CMD;
                            else index <= index+1'b1;
                SETUP_WAIT: if (setup_done) begin
                    tx <= x0; ty <= y0;
                    index <= 11'(y0)*11'd40+11'(x0);
                    if (!visible) begin
                        index <= 0;
                        insert_bit <= insert_bit<<1;
                    end
                    state <= visible ? BIN_READ : WAIT_CMD;
                end
                BIN_READ: state <= BIN_WRITE;
                BIN_WRITE: if (tx!=x1) begin
                    tx <= tx+1'b1;
                    index <= index+1'b1;
                    state <= BIN_READ;
                end else if (ty!=y1) begin
                    tx <= x0;
                    ty <= ty+1'b1;
                    index <= index+11'd40-11'(x1)+11'(x0);
                    state <= BIN_READ;
                end else begin
                    insert_bit <= insert_bit<<1;
                    state <= WAIT_CMD;
                end
                FETCH: state <= CHOOSE;
                CHOOSE: begin
                    mask <= bin_q;
                    occupied <= |bin_q;
                    id <= 0;
                    pos <= 0;
                    if (full || hist_q[bank] || |bin_q) begin
                        resolved <= resolved+1'b1;
                        state <= |bin_q ? CLEAR_TILE : LOW;
                    end else state <= ADVANCE;
                end
                CLEAR_TILE: begin
                    pos <= pos+1'b1;
                    if (pos==255) state <= BIT_TEST;
                end
                BIT_TEST: begin
                    if (mask==0) begin
                        pos <= 0;
                        state <= LOW;
                    end else if (mask[0]) state <= LOAD;
                    else begin
                        id <= id+1'b1;
                        mask <= mask>>1;
                    end
                end
                LOAD: begin
                    p <= plane_t'(plane_q);
                    id <= id+1'b1;
                    mask <= mask>>1;
                    state <= INIT_PLANE;
                end
                INIT_PLANE: begin
                    ea <= p.a.origin; eb <= p.b.origin; ec <= p.c.origin; z <= p.z;
                    ix <= tx; iy <= ty;
                    pos <= 0;
                    state <= OFFSET_X;
                end
                OFFSET_X: if (ix==0) state <= OFFSET_Y;
                else begin
                    ea <= ea+(34'($signed(p.a.sx))<<<4);
                    eb <= eb+(34'($signed(p.b.sx))<<<4);
                    ec <= ec+(34'($signed(p.c.sx))<<<4);
                    z <= z+(p.zx<<<4);
                    ix <= ix-1'b1;
                end
                OFFSET_Y: if (iy==0) begin
                    ra <= ea; rb <= eb; rc <= ec; rz <= z;
                    state <= SAMPLE;
                end else begin
                    ea <= ea+(34'($signed(p.a.sy))<<<4);
                    eb <= eb+(34'($signed(p.b.sy))<<<4);
                    ec <= ec+(34'($signed(p.c.sy))<<<4);
                    z <= z+(p.zy<<<4);
                    iy <= iy-1'b1;
                end
                SAMPLE: begin
                    pos <= pos+1'b1;
                    if (pos[3:0]==15) begin
                        ra <= ra+34'($signed(p.a.sy)); ea <= ra+34'($signed(p.a.sy));
                        rb <= rb+34'($signed(p.b.sy)); eb <= rb+34'($signed(p.b.sy));
                        rc <= rc+34'($signed(p.c.sy)); ec <= rc+34'($signed(p.c.sy));
                        rz <= rz+p.zy; z <= rz+p.zy;
                    end else begin
                        ea <= ea+34'($signed(p.a.sx));
                        eb <= eb+34'($signed(p.b.sx));
                        ec <= ec+34'($signed(p.c.sx));
                        z <= z+p.zx;
                    end
                    if (pos==255) state <= FLUSH;
                end
                FLUSH: state <= BIT_TEST;
                LOW: begin
                    address <= row_base+pixel_offset;
                    pos <= pos+1'b1;
                    state <= HIGH;
                end
                HIGH: begin
                    lo <= occupied ? old_pixel[15:0] : clear_color;
                    state <= PACK;
                end
                PACK: begin
                    data <= {occupied ? old_pixel[15:0] : clear_color,lo};
                    state <= SEND;
                end
                SEND: if (write_ready) begin
                    pos <= pos+1'b1;
                    state <= pos==255 ? ADVANCE : LOW;
                end
                ADVANCE: if (index==1199) state <= DRAIN;
                else begin
                    index <= index+1'b1;
                    if (tx==39) begin tx <= 0; ty <= ty+1'b1; end
                    else tx <= tx+1'b1;
                    state <= FETCH;
                end
                DRAIN: if (drained) begin
                    sealed_frame <= 0;
                    if (resolved==0) final_cycles <= cycles+1'b1;
                    if (bank) prev1 <= clear_color;
                    else prev0 <= clear_color;
                    metadata_valid[bank] <= 1;
                    state <= PRESENT;
                end
                PRESENT: if (present_ready) state <= SWAP;
                SWAP: if (present_done) begin
                    completed_seq <= present_seq;
                    presentation_delay <= cycles-final_cycles;
                    last_frame <= {timestamp,payload[23:0],resolved,final_cycles,
                                   input_bytes,1'b0,num_tri};
                    state <= WAIT_CMD;
                end
                default: state <= WAIT_CMD;
            endcase
        end
    end
endmodule
