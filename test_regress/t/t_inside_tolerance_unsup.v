// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2020 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

module t;
  real r;
  bit b;
  int v;

  covergroup cg;
    coverpoint v {
      bins b1 = {[1492 +/- 2]};
      bins b2 = {[1490 +%- 10]};
    }
  endgroup

  // A tolerance range of a binsof intersect, in a cross of coverpoints with bins
  covergroup cg2;
    cpa: coverpoint v {bins low[] = {[0 : 3]};}
    cpb: coverpoint b;
    cx: cross cpa, cpb {bins two = binsof (cpa) intersect {[2 +/- 1]};}
  endgroup

endmodule
