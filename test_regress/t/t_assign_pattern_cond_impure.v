// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A member with side effects of an assignment pattern or unpacked array concatenation
// that is an operand of a conditional, outside any concatenation item, is evaluated only
// where selected (IEEE 1800-2023 11.4.11)

module t;
  typedef int iq_t[$];
  typedef struct {
    int a;
    int b;
  } st_t;
  int fxCalls;
  int sv;
  bit s;
  bit ns;
  iq_t p;
  iq_t q;
  st_t sp;
  st_t sq;
  function automatic int fx(int v);
    ++fxCalls;
    return v * 3 + 1;
  endfunction

  initial begin
    s = 1'($urandom_range(1, 1));
    ns = ~s;
    p = '{4};
    sp = '{a: 5, b: 6};
    sv = 100;
    fxCalls = 0;
    // Typed pattern in the unselected operand
    q = s ? p : iq_t'{fx(1)};
    `checkd(fxCalls, 0);
    `checkd(q.size(), 1);
    `checkd(q[0], 4);
    // And where selected
    q = ns ? p : iq_t'{fx(1)};
    `checkd(fxCalls, 1);
    `checkd(q[0], 4);
    fxCalls = 0;
    // Pattern without a type
    q = s ? p : '{fx(1), 2};
    `checkd(fxCalls, 0);
    `checkd(q.size(), 1);
    // Unpacked array concatenation
    q = s ? p : {fx(1), 2};
    `checkd(fxCalls, 0);
    `checkd(q.size(), 1);
    q = (ns ? {fx(18)} : p);
    `checkd(fxCalls, 0);
    `checkd(q[0], 4);
    // Structure pattern, increment and assignment members
    sq = s ? sp : st_t'{a: fx(2), b: ++sv};
    `checkd(fxCalls, 0);
    `checkd(sv, 100);
    `checkd(sq.a, 5);
    q = ns ? iq_t'{(sv = 7)} : p;
    `checkd(sv, 100);
    // Nested conditionals
    q = s ? (ns ? iq_t'{fx(3)} : p) : iq_t'{fx(4)};
    `checkd(fxCalls, 0);
    `checkd(q[0], 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
