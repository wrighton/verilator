// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Unpacked array members of a structure assignment pattern, also in a constant function
module t;
  typedef struct {
    int a;
    real r;
    int ua[2];
    bit [3:0] pa[2];
  } s_t;

  function automatic int fr();
    s_t v;
    v = '{a: 1, r: 1.0, ua: '{4, 5}, pa: '{4'h3, 4'hc}};
    return v.a + v.ua[1] + int'(v.r) + int'(v.pa[1]);
  endfunction
  localparam int FR = fr();

  s_t w;
  int x = 7;

  initial begin
    `checkd(FR, 1 + 5 + 1 + 12);
    w = '{a: x, r: 2.0, ua: '{x, x + 1}, pa: '{4'h1, 4'h2}};
    `checkd(w.a, 7);
    `checkd(w.ua[0], 7);
    `checkd(w.ua[1], 8);
    `checkd(w.pa[0], 4'h1);
    `checkd(w.pa[1], 4'h2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
