// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The right operand of &&, || or -> holding an assignment pattern with a member with side
// effects is not evaluated where the left operand decides (IEEE 1800-2023 11.4.7)

module t;
  typedef int iq_t[$];
  int fxCalls;
  int sv;
  int res;
  bit s;
  bit ns;
  iq_t p;
  function automatic int fx(int v);
    ++fxCalls;
    return v * 3 + 1;
  endfunction

  initial begin
    s = 1'($urandom_range(1, 1));
    ns = ~s;
    p = '{4};
    sv = 100;
    fxCalls = 0;
    res = 32'(ns && (iq_t'{fx(1)} == p));
    `checkd(fxCalls, 0);
    `checkd(res, 0);
    res = 32'(s || (iq_t'{fx(1)} == p));
    `checkd(fxCalls, 0);
    `checkd(res, 1);
    res = 32'(ns -> (iq_t'{fx(1)} == p));
    `checkd(fxCalls, 0);
    `checkd(res, 1);
    res = 32'(ns && (iq_t'{++sv} == p));
    `checkd(sv, 100);
    // Also with a conditional in that operand
    res = 32'(ns && ((s ? iq_t'{fx(1)} : p) == p));
    `checkd(fxCalls, 0);
    // And where the left operand selects the right one
    res = 32'(s && (iq_t'{fx(1)} == p));
    `checkd(fxCalls, 1);
    `checkd(res, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
