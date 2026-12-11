// SPDX-License-Identifier: MIT
// -----------------------------------------------------------------------------
// median3x3_core
//   Median of a 3x3 window with the 19 compare-exchange network of Paeth and
//   Smith (as popularised by N. Devillard's opt_med9), one register per level.
//
//   cx(a,b): if (v[a] > v[b]) swap, so v[a] keeps the smaller value.
//     L1 cx(1,2) cx(4,5) cx(7,8)    L2 cx(0,1) cx(3,4) cx(6,7)
//     L3 cx(1,2) cx(4,5) cx(7,8)    L4 cx(0,3) cx(5,8) cx(4,7)
//     L5 cx(3,6) cx(1,4) cx(2,5)    L6 cx(4,7)
//     L7 cx(4,2)                    L8 cx(6,4)
//     L9 cx(4,2)                    median = v[4]
//   Latency: 9 cycles. Throughput: one window per cycle.
//   Synthesis removes registers and comparators whose results are unused.
//
//   Author : Omar Elsayed. First version 2023 (BEng FYP, UTM); revised 2026.
// -----------------------------------------------------------------------------
`timescale 1ns / 1ps
`default_nettype none

module median3x3_core #(
    parameter integer DW = 8
) (
    input  wire            clk,
    input  wire            rst_n,
    input  wire            in_valid,
    input  wire            in_sof,
    input  wire            in_eof,
    input  wire [9*DW-1:0] in_window,
    output wire            out_valid,
    output wire            out_sof,
    output wire            out_eof,
    output wire [DW-1:0]   out_pixel
);
    localparam integer LEVELS = 9;

    // Three compare-exchange slots per level, {a,b} as two hex digits; F = unused.
    function [23:0] level_pairs;
        input integer lv;
        begin
            case (lv)
                0: level_pairs = {8'h12, 8'h45, 8'h78};
                1: level_pairs = {8'h01, 8'h34, 8'h67};
                2: level_pairs = {8'h12, 8'h45, 8'h78};
                3: level_pairs = {8'h03, 8'h58, 8'h47};
                4: level_pairs = {8'h36, 8'h14, 8'h25};
                5: level_pairs = {8'h47, 8'hFF, 8'hFF};
                6: level_pairs = {8'h42, 8'hFF, 8'hFF};
                7: level_pairs = {8'h64, 8'hFF, 8'hFF};
                default: level_pairs = {8'h42, 8'hFF, 8'hFF};
            endcase
        end
    endfunction

    // One compare-exchange level applied to a packed window. Blocking
    // assignments inside a function are fine; older Verilator flags them.
    /* verilator lint_off BLKSEQ */
    function [9*DW-1:0] cx_level;
        input [9*DW-1:0] din;
        input integer    lv;
        integer p;
        reg [3:0]    a, b;
        reg [23:0]   pr;
        reg [DW-1:0] va, vb;
        begin
            cx_level = din;
            pr = level_pairs(lv);
            for (p = 0; p < 3; p = p + 1) begin
                a = pr[23 - 8*p -: 4];
                b = pr[19 - 8*p -: 4];
                if (a != 4'd15) begin
                    va = din[a*DW +: DW];
                    vb = din[b*DW +: DW];
                    if (va > vb) begin
                        cx_level[a*DW +: DW] = vb;
                        cx_level[b*DW +: DW] = va;
                    end
                end
            end
        end
    endfunction
    /* verilator lint_on BLKSEQ */

    wire [9*DW-1:0] lvl [0:LEVELS];
    wire [LEVELS:0] lv_v, lv_s, lv_e;
    assign lvl[0] = in_window;
    assign lv_v[0] = in_valid;
    assign lv_s[0] = in_sof;
    assign lv_e[0] = in_eof;

    genvar g;
    generate
        for (g = 0; g < LEVELS; g = g + 1) begin : g_level
            reg [9*DW-1:0] q;
            reg            qv, qs, qe;
            always @(posedge clk) q <= cx_level(lvl[g], g);
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) {qv, qs, qe} <= 3'b000;
                else        {qv, qs, qe} <= {lv_v[g], lv_s[g], lv_e[g]};
            end
            assign lvl[g+1]  = q;
            assign lv_v[g+1] = qv;
            assign lv_s[g+1] = qs;
            assign lv_e[g+1] = qe;
        end
    endgenerate

    assign out_pixel = lvl[LEVELS][4*DW +: DW];
    assign out_valid = lv_v[LEVELS];
    assign out_sof   = lv_s[LEVELS];
    assign out_eof   = lv_e[LEVELS];
endmodule

`default_nettype wire
