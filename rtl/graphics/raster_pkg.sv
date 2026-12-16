`timescale 1ns/1ps
package raster_pkg;
    typedef struct packed {
        logic signed [33:0] origin;
        logic signed [20:0] sx, sy;
    } line_t;

    typedef struct packed {
        line_t a,b,c;
        logic signed [63:0] z, zx, zy;
        logic [15:0] color;
    } plane_t;
endpackage
