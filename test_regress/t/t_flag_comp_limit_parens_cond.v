// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The operand right of '&&' or '||', or an arm of '?:', is evaluated only where the operands
// before it select it (IEEE 1800-2023 11.4.7, 11.4.11), also in an expression deep enough to be
// split for the C++ compiler

class Node;
  int v;
  int calls;
  function int get();
    ++calls;
    return v;
  endfunction
endclass

module t;
  bit [6:0] k = 7'h7f;
  bit [6:0] z = 7'h00;
  int w[5] = '{1, 2, 3, 4, 5};
  int calls = 0;

  function automatic bit count(output int o);
    ++calls;
    o = calls;
    return 1'b1;
  endfunction

  initial begin
    automatic Node h = null;
    automatic int hits = 0;
    automatic int r;
    automatic int o = 0;
    // Runtime values, not folded
    if ($test$plusargs("none")) begin
      k = 0;
      z = 7'h7f;
      w[0] = 0;
      h = new;
    end

    // Test: a null handle guards a read through it
    if (h != null && (k[0] && (k[1] && (k[2] && (k[3] && (k[4] && h.v == 1)))))) ++hits;
    `checkd(hits, 0);
    if (h == null || (z[0] || (z[1] || (z[2] || (z[3] || (z[4] || h.v == 1)))))) ++hits;
    `checkd(hits, 1);
    r = (h == null) ? -1 : (k[0] ? (k[1] ? (k[2] ? (k[3] ? (k[4] ? h.v : 5) : 4) : 3) : 2) : 1);
    `checkd(r, -1);
    if (h != null && (k[0] && (k[1] && (k[2] && (k[3] && (k[4] && h.get() == 1)))))) ++hits;
    `checkd(hits, 1);
    r = (h == null) ? -1 : (k[0] ? (2 + (k[1] ? (3 + (k[2] ? (5 + h.v) : 3)) : 2)) : 1);
    `checkd(r, -1);
    r = (h != null && (k[0] && (w[0] + (w[1] + (w[2] + (w[3] + (w[4] + h.v))))) == 15)) ? 7 : 8;
    `checkd(r, 8);

    // Test: a function with an output argument is not called where it is not selected
    if (z[6] && (k[0] && (k[1] && (k[2] && (k[3] && (k[4] && count(o))))))) ++hits;
    `checkd(calls, 0);
    `checkd(o, 0);
    r = z[6] ? int'(k[0] && (k[1] && (k[2] && (k[3] && (k[4] && count(o)))))) : 7;
    `checkd(calls, 0);
    `checkd(r, 7);

    // Test: an increment is not evaluated where it is not selected
    if (z[6] && (k[0] && (k[1] && (k[2] && (k[3] && (k[4] && (calls++ > 0))))))) ++hits;
    `checkd(calls, 0);
    `checkd(hits, 1);

    // Test: an expression without side effects is evaluated as selected
    if (z[6] || (k[0] && (k[1] && (k[2] && (k[3] && (k[4] && k[5])))))) ++hits;
    `checkd(hits, 2);

    // Test: with the handle set, each operand is evaluated once, in order
    if (!$test$plusargs("none")) h = new;
    h.v = 1;
    hits = 0;
    if (h != null && (k[0] && (k[1] && (k[2] && (k[3] && (k[4] && h.v == 1)))))) ++hits;
    `checkd(hits, 1);
    if (h == null || (z[0] || (z[1] || (z[2] || (z[3] || (z[4] || h.v == 2)))))) ++hits;
    `checkd(hits, 1);
    r = (h == null) ? -1 : (k[0] ? (k[1] ? (k[2] ? (k[3] ? (k[4] ? h.v : 5) : 4) : 3) : 2) : 1);
    `checkd(r, 1);
    r = (h == null) ? -1 : (k[0] ? (2 + (k[1] ? (3 + (k[2] ? (5 + h.v) : 3)) : 2)) : 1);
    `checkd(r, 11);
    h.v = 0;
    r = (h != null && (k[0] && (w[0] + (w[1] + (w[2] + (w[3] + (w[4] + h.v))))) == 15)) ? 7 : 8;
    `checkd(r, 7);
    h.v = 1;
    if (h != null && (k[0] && (k[1] && (k[2] && (k[3] && (k[4] && h.get() == 1)))))) ++hits;
    `checkd(hits, 2);
    `checkd(h.calls, 1);
    if (k[6] && (k[0] && (k[1] && (k[2] && (k[3] && (k[4] && count(o))))))) ++hits;
    `checkd(hits, 3);
    `checkd(calls, 1);
    `checkd(o, 1);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
