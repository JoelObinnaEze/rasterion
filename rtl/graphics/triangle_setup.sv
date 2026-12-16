`timescale 1ns/1ps
// Rotate the three vertices through one pair of multipliers. Negating all
// opposite edges reverses winding without changing their depth association.
module triangle_setup (
    input logic clk, rst, start,
    input command_pkg::command_t cmd,
    output logic done, visible,
    output logic [5:0] left_tile, right_tile, top_tile, bottom_tile,
    output raster_pkg::plane_t plane
);
    import raster_pkg::*;
    typedef enum logic [4:0] {
        IDLE, DELTA, MULTIPLY, EDGE_SAVE, AREA_SUM, NORMALIZE, SELECT_TERM,
        MAC, MAGNITUDE, DIVIDE, SIGN_RESULT, STORE, FINISH
    } state_t;
    state_t state;
    logic signed [16:0] ax,ay,bx,by,cx,cy,dx,dy,px,py;
    logic signed [16:0] xmin,xmax,ymin,ymax;
    logic signed [33:0] prod_x,prod_y,area;
    line_t e0,e1,e2;
    logic [15:0] za,zb,zc;
    logic [1:0] step;
    logic signed [63:0] term,acc,answer;
    logic [15:0] weight;
    logic [5:0] count;
    logic [1:0] vertex;
    logic [63:0] quotient;
    logic [31:0] remainder;
    logic negative;
    wire [32:0] difference = {remainder,quotient[63]} - {1'b0,area[31:0]};

    function automatic line_t orient(input line_t e,input logic flip);
        line_t r;
        r.origin = flip ? -e.origin : e.origin;
        r.sx = flip ? -e.sx : e.sx;
        r.sy = flip ? -e.sy : e.sy;
        return r;
    endfunction

    function automatic line_t coverage(input line_t e);
        line_t r;
        r = e;
        if (!($signed(e.sx)>0 || (e.sx==0 && $signed(e.sy)>0)))
            r.origin = e.origin - 1'b1;
        return r;
    endfunction

    function automatic logic signed [63:0] component(input line_t e,input logic [1:0] index);
        case(index)
            0: return 64'($signed(e.origin));
            1: return 64'($signed(e.sx));
            default: return 64'($signed(e.sy));
        endcase
    endfunction

    always_ff @(posedge clk) begin
        done <= 0;
        if (rst) state <= IDLE;
        else case(state)
            IDLE: if (start) begin
                ax <= 17'($signed(cmd.arg0)); ay <= 17'($signed(cmd.arg1)); za <= cmd.arg2;
                bx <= 17'($signed(cmd.arg3)); by <= 17'($signed(cmd.arg4)); zb <= cmd.arg5;
                cx <= 17'($signed(cmd.arg6)); cy <= 17'($signed(cmd.arg7)); zc <= cmd.arg8;
                xmin <= 17'($signed(cmd.arg0)); xmax <= 17'($signed(cmd.arg0));
                ymin <= 17'($signed(cmd.arg1)); ymax <= 17'($signed(cmd.arg1));
                plane.color <= cmd.arg9;
                step <= 0;
                state <= DELTA;
            end
            DELTA: begin
                dx <= cx-bx; dy <= cy-by;
                px <= 17'sd8-bx; py <= 17'sd8-by;
                if (bx < xmin) xmin <= bx;
                if (bx > xmax) xmax <= bx;
                if (by < ymin) ymin <= by;
                if (by > ymax) ymax <= by;
                state <= MULTIPLY;
            end
            MULTIPLY: begin
                prod_x <= dx * py;
                prod_y <= dy * px;
                state <= EDGE_SAVE;
            end
            EDGE_SAVE: begin
                e0 <= e1; e1 <= e2;
                e2.origin <= prod_x-prod_y;
                e2.sx <= {-dy,4'b0};
                e2.sy <= {dx,4'b0};
                ax <= bx; bx <= cx; cx <= ax;
                ay <= by; by <= cy; cy <= ay;
                step <= step+1'b1;
                state <= step==2 ? AREA_SUM : DELTA;
            end
            AREA_SUM: begin
                area <= e0.origin+e1.origin+e2.origin;
                left_tile <= xmin<8 ? 6'd0 : 6'((xmin+17'sd7)>>>8);
                right_tile <= xmax>=10232 ? 6'd39 : 6'((xmax-17'sd8)>>>8);
                top_tile <= ymin<8 ? 6'd0 : 6'((ymin+17'sd7)>>>8);
                bottom_tile <= ymax>=7672 ? 6'd29 : 6'((ymax-17'sd8)>>>8);
                state <= NORMALIZE;
            end
            NORMALIZE: begin
                e0 <= orient(e0,area[33]);
                e1 <= orient(e1,area[33]);
                e2 <= orient(e2,area[33]);
                if (area[33]) area <= -area;
                step <= 0;
                vertex <= 0;
                acc <= 0;
                visible <= 0;
                if (area==0 || xmin>10232 || xmax<8 || ymin>7672 || ymax<8 ||
                    ((xmin+17'sd7)>>>4)>((xmax-17'sd8)>>>4) ||
                    ((ymin+17'sd7)>>>4)>((ymax-17'sd8)>>>4))
                    state <= FINISH;
                else begin
                    visible <= 1;
                    state <= SELECT_TERM;
                end
            end
            SELECT_TERM: begin
                case (vertex)
                    0: begin term <= component(e0,step); weight <= za; end
                    1: begin term <= component(e1,step); weight <= zb; end
                    default: begin term <= component(e2,step); weight <= zc; end
                endcase
                count <= 15;
                state <= MAC;
            end
            MAC: begin
                if (weight[0]) acc <= acc+term;
                weight <= weight>>1;
                term <= term<<<1;
                count <= count-1'b1;
                if (count==0) begin
                    vertex <= vertex+1'b1;
                    state <= vertex==2 ? MAGNITUDE : SELECT_TERM;
                end
            end
            MAGNITUDE: begin
                // |area| <= 65535^2. The normalized remainder fits 32 bits.
                negative <= acc[63];
                quotient <= (acc[63] ? -acc : acc)<<12;
                remainder <= 0;
                count <= 63;
                state <= DIVIDE;
            end
            DIVIDE: begin
                quotient <= {quotient[62:0], !difference[32]};
                remainder <= difference[32] ? {remainder[30:0],quotient[63]} : difference[31:0];
                count <= count-1'b1;
                if (count==0) state <= SIGN_RESULT;
            end
            SIGN_RESULT: begin
                answer <= negative ? -$signed(quotient) : $signed(quotient);
                state <= STORE;
            end
            STORE: begin
                case (step)
                    0: plane.z <= answer;
                    1: plane.zx <= answer;
                    default: plane.zy <= answer;
                endcase
                plane.a <= coverage(e0);
                plane.b <= coverage(e1);
                plane.c <= coverage(e2);
                step <= step+1'b1;
                vertex <= 0;
                acc <= 0;
                state <= step==2 ? FINISH : SELECT_TERM;
            end
            FINISH: begin done <= 1; state <= IDLE; end
            default: state <= IDLE;
        endcase
    end
endmodule
