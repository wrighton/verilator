// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Forced values narrower than 64 bits, also left of an overlapping force, read exactly

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

module t;
  logic [2:0] c3 = 0;
  logic [5:0] c6 = 0;
  logic [12:0] s13 = 0;
  logic [27:0] i28 = 0;
  logic [27:0] i28s = 0;
  logic [40:0] q41 = 0;
  logic [95:0] w96 = 0;
  logic [2:0] v3 = 3'h5;
  logic [95:0] v96 = 96'h0123_4567_89ab_cdef_0123_4567;

  initial begin
    force c3 = v3;
    force c6[4:1] = 4'ha;
    force s13[10:3] = 8'hc3;
    force i28 = 28'h123_4567;
    force i28[27:20] = 8'h9a;
    force i28s[18:5] = 14'h2abc;
    force q41[38:2] = 37'h1_2345_6789;
    force w96 = v96;
    force w96[95:40] = 56'hff_eeee_dddd_cccc;
    #1;
    `checkh(c3, 3'h5);
    `checkh(c6, 6'h14);
    `checkh(s13, 13'h618);
    `checkh(i28, 28'h9a3_4567);
    `checkh(i28s, 28'h005_5780);
    `checkh(q41, 41'h4_8d15_9e24);
    `checkh(w96, 96'hffee_eedd_ddcc_ccef_0123_4567);
    v3 = 3'h2;
    v96 = 96'h7654_3210_fedc_ba98_7654_3210;
    #1;
    `checkh(c3, 3'h2);
    `checkh(w96, 96'hffee_eedd_ddcc_cc98_7654_3210);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
