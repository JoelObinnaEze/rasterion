`timescale 1ns/1ps

module spi_mode0_slave (
    input  logic clk,
    input  logic rst,
    input  logic spi_sclk,
    input  logic spi_cs_n,
    input  logic spi_mosi,
    output logic spi_miso,
    input  logic [7:0] status_byte,
    output logic frame_start,
    output logic frame_end,
    output logic byte_valid,
    input  logic byte_ready,
    output logic [7:0] byte_data,
    output logic partial_byte_error,
    output logic downstream_overflow
);
    // Require three agreeing synchronized samples before accepting a
    // clock or select edge. At 81 MHz each 1 MHz half-period spans 40.
    logic [1:0] sclk_history, cs_history;
    (* async_reg = "true" *) logic sclk_meta;
    (* async_reg = "true" *) logic sclk_sync;
    logic sclk_previous;
    (* async_reg = "true" *) logic cs_meta;
    (* async_reg = "true" *) logic cs_sync;
    logic cs_previous;
    (* async_reg = "true" *) logic mosi_meta;
    (* async_reg = "true" *) logic mosi_sync;
    logic [6:0] receive_shift;
    logic [7:0] transmit_shift;
    logic [2:0] bit_count;
    logic sclk_rising;
    logic sclk_falling;
    logic cs_falling;
    logic cs_rising;

    always_comb begin
        sclk_rising = &{sclk_history, sclk_sync} && !sclk_previous;
        sclk_falling = ~|{sclk_history, sclk_sync} && sclk_previous;
        cs_falling = ~|{cs_history, cs_sync} && cs_previous;
        cs_rising = &{cs_history, cs_sync} && !cs_previous;
        spi_miso = spi_cs_n ? 1'b0 : transmit_shift[7];
    end

    always_ff @(posedge clk) begin
        if (rst) begin
            sclk_meta <= 1'b0;
            sclk_sync <= 1'b0;
            sclk_history <= '0;
            cs_history <= '1;
            sclk_previous <= 1'b0;
            cs_meta <= 1'b1;
            cs_sync <= 1'b1;
            cs_previous <= 1'b1;
            mosi_meta <= 1'b0;
            mosi_sync <= 1'b0;
            receive_shift <= '0;
            transmit_shift <= '0;
            bit_count <= '0;
            frame_start <= 1'b0;
            frame_end <= 1'b0;
            byte_valid <= 1'b0;
            byte_data <= '0;
            partial_byte_error <= 1'b0;
            downstream_overflow <= 1'b0;
        end else begin
            sclk_meta <= spi_sclk;
            sclk_sync <= sclk_meta;
            sclk_history <= {sclk_history[0], sclk_sync};
            if (sclk_rising || sclk_falling) sclk_previous <= sclk_sync;
            cs_meta <= spi_cs_n;
            cs_sync <= cs_meta;
            cs_history <= {cs_history[0], cs_sync};
            if (cs_rising || cs_falling) cs_previous <= cs_sync;
            mosi_meta <= spi_mosi;
            mosi_sync <= mosi_meta;

            frame_start <= 1'b0;
            frame_end <= 1'b0;
            byte_valid <= 1'b0;
            partial_byte_error <= 1'b0;
            downstream_overflow <= 1'b0;

            if (cs_falling) begin
                receive_shift <= '0;
                transmit_shift <= status_byte;
                bit_count <= '0;
                frame_start <= 1'b1;
            end else if (cs_rising) begin
                frame_end <= 1'b1;
                partial_byte_error <= bit_count != 0;
                bit_count <= '0;
            end else if (!cs_previous) begin
                if (sclk_rising) begin
                    receive_shift <= {receive_shift[5:0], mosi_sync};
                    if (bit_count == 3'd7) begin
                        byte_data <= {receive_shift, mosi_sync};
                        byte_valid <= 1'b1;
                        downstream_overflow <= !byte_ready;
                        bit_count <= '0;
                    end else begin
                        bit_count <= bit_count + 1'b1;
                    end
                end

                if (sclk_falling) begin
                    transmit_shift <= bit_count == 0
                                    ? status_byte
                                    : {transmit_shift[6:0], 1'b0};
                end
            end
        end
    end
endmodule
