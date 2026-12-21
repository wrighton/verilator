// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // Functions calling each other, the first of them reached by a call from another function
  function automatic int f(int x);
    if (x <= 0) return 0;
    return g(x - 1) + 1;
  endfunction
  function automatic int g(int x);
    if (x <= 0) return 0;
    return f(x - 1) + 2;
  endfunction
  function automatic int h(int x);
    return f(x) * 10;
  endfunction
  localparam int P = h(5);
  // Functions calling each other, reached first through one function and again through another
  function automatic int both(int x);
    return via_p(x) + via_d(x);
  endfunction
  function automatic int via_p(int x);
    return p(x);
  endfunction
  function automatic int via_d(int x);
    return via_q(x);
  endfunction
  function automatic int via_q(int x);
    return q(x);
  endfunction
  function automatic int p(int x);
    if (x <= 0) return 0;
    return q(x - 1) + 1;
  endfunction
  function automatic int q(int x);
    if (x <= 0) return 0;
    return p(x - 1) + 2;
  endfunction
  int v = 3;
  initial begin
    `checkd(P, 70);
    `checkd(f(v), 4);
    `checkd(g(v), 5);
    `checkd(both(v), 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
