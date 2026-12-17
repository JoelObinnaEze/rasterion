`timescale 1ns/1ps
// Real link, renderer, CDC, SDRAM adapter and scanout. Only the vendor IP,
// display sink and Pico SPI master are modeled. Clock ratio 162:81:25.2.
module tb_rasterion;
    logic clk,mem_clk,pixel_clk,rst;
    initial begin mem_clk=0; forever #7 mem_clk=!mem_clk; end
    initial begin clk=0; forever #14 clk=!clk; end
    initial begin pixel_clk=0; forever #45 pixel_clk=!pixel_clk; end
    logic spi_cs_n,spi_mosi,spi_sclk,spi_miso,ready;
    logic draw_bank,draw_allowed,committed,drained,write_valid,write_ready;
    logic present_valid,present_ready,present_pending,present_done;
    logic [7:0] present_seq,swap_seq;
    logic [21:0] address,mem_address,draw_base;
    logic [32:0] data,mem_data;
    logic [255:0] counters,mem_counters;
    logic [15:0] errors,pixel;
    logic initialized,mem_valid,mem_ready,mem_commit,swap_valid,swap_ready,swap_done;
    logic active_video,vblank_start,underflow,mem_error;
    logic [9:0] x,y;
    logic [2:0] entries;
    logic controller_busy_n,controller_ack,controller_read_valid,controller_write_n,controller_read_n;
    logic [20:0] controller_address;
    logic [31:0] controller_read_data,controller_write_data;
    logic [7:0] controller_data_len;
    logic [3:0] controller_data_mask;
    logic [31:0] memory[0:307199],golden[0:153599];
    logic [7:0] stream[0:212];
    logic [7:0] snapshot[0:59];
    logic [18:0] ptr;
    int remaining,latency,writes;

    /* verilator lint_off PINCONNECTEMPTY */
    graphics_command_link link (
        .clk,.rst,.spi_cs_n,.spi_mosi,.spi_sclk,.spi_miso,.ready,
        .draw_allowed,.draw_bank,.committed,.drained,.counters,
        .write_valid,.write_ready,.write_pixel_address(address),.write_data(data),
        .present_valid,.present_ready,.present_pending,.present_done,
        .present_sequence(present_seq),.graphics_busy(),.protocol_error_latched(),
        .link_error_count(errors),.command_count(entries)
    );
    render_bridge bridge(.mem_rst(rst),.mem_bank(|draw_base),.*);
    video_timing timing(.clk(pixel_clk),.rst,.x,.y,.active_video,.vblank_start,
                        .hsync(),.vsync(),.line_start(),.frame_start());
    sdram_framebuffer_core fb(
        .controller_clk(mem_clk),.controller_rst(rst),.pixel_clk,.pixel_rst(rst),
        .active_video,.vblank_start,.vblank_active(y>=480),.pixel,.framebuffer_ready(initialized),
        .initialization_active(),.prefetch_active(),.prefetch_complete(),.scanout_enabled(),
        .scanout_underflow(underflow),.write_protocol_error(mem_error),
        .renderer_write_valid(mem_valid),.renderer_write_ready(mem_ready),
        .renderer_write_pixel_address(mem_address),.renderer_write_data(mem_data),
        .present_valid(swap_valid),.present_ready(swap_ready),.present_sequence(swap_seq),
        .present_pending(),.present_done(swap_done),.completed_sequence(),.front_buffer_base(),
        .draw_buffer_base(draw_base),.draw_allowed(),.writes_committed(),
        .committed(mem_commit),.counters(mem_counters),.controller_init_done(!rst),.*
    );
    /* verilator lint_on PINCONNECTEMPTY */

    always @(posedge mem_clk) begin
        controller_ack <= 0;
        controller_read_valid <= 0;
        if (rst) begin
            remaining <= 0; latency <= 0; writes <= 0;
            controller_busy_n <= 1;
        end else if (!controller_write_n || !controller_read_n) begin
            if (!controller_busy_n || controller_address>=307200 ||
                !(controller_data_mask inside {4'h0,4'hf})) $fatal;
            controller_busy_n <= 0;
            controller_ack <= 1;
            latency <= 1+int'(controller_address[2:0]);
            if (!controller_write_n) begin
                if (controller_data_len!=0) $fatal;
                if (controller_data_mask==0)
                    memory[controller_address[18:0]] <= controller_write_data;
                if (initialized && controller_data_mask==0) begin
                    if (controller_address<153600 || draw_base!=307200) $fatal(1,"front write");
                    writes <= writes+1;
                end
            end else begin
                ptr <= controller_address[18:0];
                remaining <= int'(controller_data_len)+1;
            end
        end else if (latency>0) latency <= latency-1;
        else if (remaining>0) begin
            controller_read_valid <= 1;
            controller_read_data <= memory[ptr];
            ptr <= ptr+1'b1;
            remaining <= remaining-1;
        end else controller_busy_n <= 1;
        if (swap_valid && (writes!=153600 || !fb.writes_committed)) $fatal(1,"swap fence");
        if (mem_error || underflow) $fatal(1,"memory or FIFO error");
    end

    always @(posedge pixel_clk) if (active_video && draw_base==0 && initialized) begin
        if (pixel!==golden[int'(y)*320+int'(x)/2][x[0]*16+:16]) $fatal(1,"scanout %d,%d",x,y);
    end

    task automatic transfer(input logic [7:0] tx,output logic [7:0] rx);
        for (int bit_id=7;bit_id>=0;bit_id--) begin
            spi_mosi=tx[bit_id];
            #1120; spi_sclk=1;
            #1; rx[bit_id]=spi_miso;
            #1119; spi_sclk=0;
        end
    endtask
    task automatic read_status;
        logic [7:0] result;
        spi_cs_n=0; #500;
        transfer(8'h5a,result);
        if (result[7:4]!=1 || !result[2] || result[3] || result[1] || result[0]!=ready) $fatal;
        for (int i=0;i<60;i++) transfer(0,snapshot[i]);
        #500; spi_cs_n=1; #500;
        if (snapshot[0]!=2) $fatal(1,"status version");
    endtask

    initial begin
        logic [7:0] rx;
        int offset;
        $readmemh("build/sim/mesh.hex",stream);
        $readmemh("build/sim/mesh_image.hex",golden);
        spi_cs_n=1; spi_sclk=0; spi_mosi=0; rst=1;
        #400; rst=0; #300;
        // Extra data after a valid CRC must not submit BEGIN.
        spi_cs_n=0; #500;
        for (int i=0;i<9;i++) transfer(stream[i],rx);
        #500; spi_cs_n=1; #500;
        if (rx[7:4]!=1 || errors!=1 || entries!=0) $fatal(1,"malformed command accepted");
        offset=0;
        for (int n=0;n<10;n++) begin
            wait(ready);
            spi_cs_n=0; #500;
            repeat(n==0 ? 8 : n==9 ? 5 : 25) begin
                transfer(stream[offset],rx);
                offset++;
            end
            #500; spi_cs_n=1; #500;
            if (n==3) begin
                if (ready || entries!=4) $fatal(1,"packet backpressure");
                read_status();
                if (snapshot[2]!=4 || snapshot[3]!=0) $fatal(1,"status while full");
            end
        end
        wait(present_done);
        if (counters[159:128]!=32'he6c240fb) $fatal(1,"bars %h",counters[159:128]);
        wait(counters[175:168]==10);
        read_status();
        if (snapshot[5]!=10 || snapshot[8]!=8 || snapshot[9]!=213 || snapshot[45]!=10 ||
            {snapshot[19],snapshot[18],snapshot[17]}!=614400 || errors!=1 ||
            {snapshot[43],snapshot[42],snapshot[41],snapshot[40]}!=32'h10aa6114)
            $fatal(1,"mesh snapshot %p",snapshot);
        $display("PASS: mesh SPI, full FIFO snapshot, delayed SDRAM commits, VBlank, bars and mesh CRC");
        $finish;
    end
    initial begin
        repeat(20000000) @(posedge mem_clk);
        $fatal(1,"rasterion timeout");
    end
endmodule
