`timescale 1ns/1ps

module graphics_command_link #(
    parameter int unsigned FRAME_WIDTH = 640,
    parameter int unsigned FRAME_HEIGHT = 480,
    parameter int unsigned COMMAND_FIFO_DEPTH = 4
) (
    input  logic clk,
    input  logic rst,
    input  logic spi_sclk,
    input  logic spi_cs_n,
    input  logic spi_mosi,
    output logic spi_miso,
    output logic ready,
    input  logic draw_allowed,
    input  logic draw_bank, committed, drained, present_done,
    input  logic [255:0] counters,
    output logic write_valid,
    input  logic write_ready,
    output logic [21:0] write_pixel_address,
    output logic [32:0] write_data,
    output logic present_valid,
    input  logic present_ready,
    output logic [7:0] present_sequence,
    input  logic present_pending,
    output logic graphics_busy,
    output logic protocol_error_latched,
    output logic [15:0] link_error_count,
    output logic [$clog2(COMMAND_FIFO_DEPTH + 1)-1:0] command_count
);
    import command_pkg::*;

    logic [7:0] status_byte, accepted_seq, executed_seq, error_code, completed_seq;
    logic [127:0] last_frame;
    logic [479:0] snapshot;
    logic [31:0] presentation_delay;
    logic first_byte, reading;
    logic opened, poisoned, tile_busy, legacy_busy, tile_ready;
    logic legacy_valid, legacy_present, tile_valid, tile_present;
    logic [7:0] legacy_seq, tile_seq;
    logic [21:0] legacy_address, tile_address;
    logic [15:0] legacy_data;
    logic [31:0] tile_data;
    logic frame_start;
    logic frame_end;
    logic byte_valid;
    logic byte_ready;
    logic [7:0] byte_data;
    logic partial_byte_error;
    logic downstream_overflow;

    logic decoder_command_valid;
    logic decoder_command_ready;
    command_t decoder_command;
    logic decoder_protocol_error;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [15:0] decoder_protocol_error_count;

    logic fifo_command_valid, head_valid;
    logic fifo_command_ready;
    logic [$bits(command_t)-1:0] fifo_command_data;
    command_t fifo_command;

    logic unsupported_command;
    logic [15:0] unsupported_command_count;
    /* verilator lint_on UNUSEDSIGNAL */
    logic link_error_event;

    initial begin
        if (COMMAND_FIFO_DEPTH == 0)
            $error("command FIFO depth must be nonzero");
    end

    always_comb begin
        ready = command_count < $clog2(COMMAND_FIFO_DEPTH + 1)'(COMMAND_FIFO_DEPTH) &&
                !decoder_command_valid;
        status_byte = reading ? snapshot[7:0] : {
            4'h1,
            present_pending,
            protocol_error_latched,
            graphics_busy,
            ready
        };
        link_error_event = decoder_protocol_error || partial_byte_error ||
                           downstream_overflow || unsupported_command;
    end

    // Register the FIFO head without freeing its slot until dispatch.
    always_ff @(posedge clk) begin
        fifo_command <= command_t'(fifo_command_data);
        if (rst || fifo_command_ready)
            head_valid <= 1'b0;
        else
            head_valid <= fifo_command_valid;
    end

    logic engine_ready;
    wire route_tile = opened || tile_busy || fifo_command.opcode[4];
    wire dispatch_tile = head_valid && route_tile && engine_ready && drained;
    assign fifo_command_ready = route_tile ? dispatch_tile && tile_ready :
                                            head_valid && engine_ready;
    assign graphics_busy = legacy_busy || tile_busy;
    assign write_valid = legacy_valid || tile_valid;
    assign write_pixel_address = tile_valid ? tile_address : legacy_address;
    assign write_data = tile_valid ? {1'b1,tile_data} : {17'b0,legacy_data};
    assign present_valid = legacy_present || tile_present;
    assign present_sequence = tile_present ? tile_seq : legacy_seq;

    tiled_renderer renderer (
        .clk, .rst, .draw_bank, .legacy_write(legacy_valid && write_ready),
        .command_valid(dispatch_tile), .cmd(fifo_command), .command_ready(tile_ready),
        .opened, .busy(tile_busy), .poisoned, .executed_seq, .error_code, .completed_seq,
        .write_valid(tile_valid), .write_ready, .committed, .drained,
        .address(tile_address), .data(tile_data),
        .present_valid(tile_present), .present_ready, .present_done,
        .present_seq(tile_seq), .last_frame, .presentation_delay
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            accepted_seq <= 0;
            reading <= 0;
            first_byte <= 0;
        end else begin
            if (decoder_command_valid && decoder_command_ready)
                accepted_seq <= decoder_command.sequence_id;
            if (frame_start) begin
                snapshot <= {presentation_delay,counters,last_frame,link_error_count,completed_seq,error_code,
                             executed_seq,accepted_seq,3'd0,draw_allowed,present_pending,
                             poisoned,tile_busy,opened,8'h02};
                first_byte <= 1;
            end
            if (byte_valid) begin
                first_byte <= 0;
                if (first_byte && byte_data==8'h5a) reading <= 1;
                if (reading) snapshot <= snapshot>>8;
            end
            if (frame_end) reading <= 0;
        end
    end

    spi_mode0_slave spi_receiver (
        .clk,
        .rst,
        .spi_sclk,
        .spi_cs_n,
        .spi_mosi,
        .spi_miso,
        .status_byte,
        .frame_start,
        .frame_end,
        .byte_valid,
        .byte_ready,
        .byte_data,
        .partial_byte_error,
        .downstream_overflow
    );

    command_decoder packet_decoder (
        .partial_byte_error,
        .clk,
        .rst,
        .frame_start,
        .frame_end,
        .byte_valid,
        .byte_ready,
        .byte_data,
        .command_valid(decoder_command_valid),
        .command_ready(decoder_command_ready),
        .command(decoder_command),
        .protocol_error(decoder_protocol_error),
        .protocol_error_count(decoder_protocol_error_count)
    );

    sync_fifo #(
        .WIDTH($bits(command_t)),
        .DEPTH(COMMAND_FIFO_DEPTH)
    ) command_fifo (
        .clk,
        .rst,
        .in_valid(decoder_command_valid),
        .in_ready(decoder_command_ready),
        .in_data(decoder_command),
        .out_valid(fifo_command_valid),
        .out_ready(fifo_command_ready),
        .out_data(fifo_command_data),
        .count(command_count)
    );

    graphics_command_engine #(
        .FRAME_WIDTH(FRAME_WIDTH),
        .FRAME_HEIGHT(FRAME_HEIGHT)
    ) command_engine (
        .clk,
        .rst,
        .command_valid(head_valid && !route_tile),
        .command_ready(engine_ready),
        .command(fifo_command),
        .draw_allowed,
        .write_valid(legacy_valid), .write_ready,
        .write_pixel_address(legacy_address), .write_data(legacy_data),
        .present_valid(legacy_present), .present_ready, .present_sequence(legacy_seq),
        .busy(legacy_busy),
        .unsupported_command,
        .unsupported_command_count
    );

    always_ff @(posedge clk) begin
        if (rst) begin
            protocol_error_latched <= 1'b0;
            link_error_count <= '0;
        end else begin
            if (link_error_event)
                protocol_error_latched <= 1'b1;

            if (link_error_event && link_error_count != 16'hffff)
                link_error_count <= link_error_count + 1'b1;
        end
    end
endmodule
