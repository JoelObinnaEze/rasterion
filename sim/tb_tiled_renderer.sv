`timescale 1ns/1ps
module tb_tiled_renderer;
    import command_pkg::*;
    logic clk, rst=1, draw_bank=1, legacy_write=0, command_valid=0;
    logic command_ready, opened, busy, poisoned;
    command_t cmd;
    logic [7:0] error_code, executed_seq, completed_seq, present_seq;
    logic write_valid, write_ready, committed, drained, present_valid;
    logic present_ready=0, present_done=0;
    logic [21:0] address;
    logic [31:0] data;
    logic [127:0] last_frame;
    logic [31:0] presentation_delay;
    tiled_renderer dut(.*);
    initial begin clk=0; forever #1 clk = !clk; end
    logic [31:0] memory [0:1][0:153599];
    logic [31:0] golden [0:153599];
    logic [6:0] pipeline;
    logic [15:0] seed;
    int words;
    assign write_ready = seed[0] && seed[3];
    assign committed = pipeline[6];
    assign drained = pipeline==0;
    always @(posedge clk) begin
        seed <= rst ? 16'h3758 : {seed[14:0], seed[15]^seed[13]^seed[12]^seed[10]};
        pipeline <= rst ? 0 : {pipeline[5:0],write_valid && write_ready};
        if (present_valid && !drained) $fatal(1,"early presentation");
        if (write_valid && write_ready) begin
            if (address[0] || address>=307200 || dut.bank!=draw_bank)
                $fatal(1,"unaligned or wrong bank");
            memory[draw_bank][address[18:1]] <= data;
        end
        if (rst || present_done) words <= 0;
        else if (committed) words <= words+1;
    end
    assert property (@(posedge clk) disable iff (rst)
        write_valid && !write_ready |=> write_valid && $stable({address,data}));
    task automatic submit(input opcode_t op);
        @(negedge clk);
        while (!command_ready) @(negedge clk);
        cmd.opcode=op;
        cmd.sequence_id=cmd.sequence_id+1'b1;
        command_valid=1;
        @(negedge clk);
        command_valid=0;
        if (executed_seq!=cmd.sequence_id) $fatal(1,"missing execution");
    endtask
    initial begin
        int trace,n,tiles,frame_id;
        logic [15:0] bg,flags,arg0,arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8,arg9;
        cmd='0;
        repeat(4) @(negedge clk);
        rst=0;
        submit(OP_TRIANGLE);
        if (error_code!=1) $fatal;
        cmd.arg1=2;
        submit(OP_BEGIN_FRAME);
        if (opened || error_code!=1) $fatal;
        cmd.arg1=0;
        submit(OP_BEGIN_FRAME);
        submit(OP_CLEAR);
        if (error_code!=3) $fatal;
        repeat(65) submit(OP_TRIANGLE);
        if (!poisoned || error_code!=2) $fatal;
        submit(OP_END_FRAME);
        if (poisoned || opened || busy || error_code!=2) $fatal;
        submit(OP_BEGIN_FRAME);
        submit(OP_ABORT_FRAME);
        if (opened) $fatal;
        submit(OP_BEGIN_FRAME);
        submit(OP_END_FRAME);
        wait(write_valid);
        @(negedge clk); rst=1;
        repeat(3) @(negedge clk);
        rst=0;
        trace=$fopen("build/sim/tiles.txt","r");
        if (trace==0) $fatal;
        frame_id=0;
        forever begin
            if ($fscanf(trace,"%d %d %d %d",n,bg,flags,tiles)!=4) $fatal;
            if (n<0) break;
            // A legacy pixel on the otherwise clear physical bank forces
            // full initialization even with the same clear color.
            if (frame_id==13) begin
                legacy_write=1;
                @(negedge clk); legacy_write=0;
                if (dut.metadata_valid[draw_bank]) $fatal;
                memory[draw_bank][0]=32'hfeed1234;
            end
            cmd.arg0=16'(bg); cmd.arg1=16'(flags);
            submit(OP_BEGIN_FRAME);
            repeat(n) begin
                if ($fscanf(trace,"%d %d %d %d %d %d %d %d %d %d",
                    arg0,arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8,arg9)!=10) $fatal;
                {cmd.arg0,cmd.arg1,cmd.arg2,cmd.arg3,cmd.arg4,cmd.arg5,cmd.arg6,cmd.arg7,cmd.arg8,cmd.arg9} = {arg0,arg1,arg2,arg3,arg4,arg5,arg6,arg7,arg8,arg9};
                submit(OP_TRIANGLE);
            end
            submit(OP_END_FRAME);
            wait(present_valid);
            if (words!=tiles*128 || present_seq!=cmd.sequence_id)
                $fatal(1,"frame %d words %d expected %d",frame_id,words,tiles*128);
            $readmemh($sformatf("build/sim/frame%0d.hex",frame_id),golden);
            for (int i=0;i<153600;i++)
                if (memory[draw_bank][i]!==golden[i])
                    $fatal(1,"frame %d x=%d y=%d got %h expected %h",
                           frame_id,i%320*2,i/320,memory[draw_bank][i],golden[i]);
            repeat(3) @(negedge clk);
            present_ready=1;
            @(negedge clk); present_ready=0;
            repeat(11) @(negedge clk);
            if (!busy || completed_seq==present_seq) $fatal(1,"early ack");
            draw_bank=!draw_bank; present_done=1;
            @(negedge clk); present_done=0;
            if (presentation_delay<11 || last_frame[127:96]==0 || completed_seq!=present_seq || int'(last_frame[7:0])!=n ||
                int'(last_frame[23:8])!=13+n*25 || int'(last_frame[71:56])!=tiles ||
                int'(last_frame[95:72])!=tiles*512) $fatal(1,"bad counters");
            $display("frame=%0d tiles=%0d bytes=%0d cycles=%0d",frame_id,tiles,
                last_frame[95:72],last_frame[55:24]);
            frame_id++;
        end
        if (frame_id!=14) $fatal;
        $display("PASS: 14 full images, 64 slots, overflow, abort, reset, stalls and commit fence");
        $finish;
    end
    initial begin
        repeat(30000000) @(posedge clk);
        $fatal(1,"timeout");
    end
endmodule
