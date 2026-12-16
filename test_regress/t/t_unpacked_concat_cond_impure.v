// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An operand with side effects of a conditional unpacked array concatenation item is
// evaluated only where selected (IEEE 1800-2023 11.4.11)

module t;
  typedef int iq_t[$];
  int q[$];
  int fxCalls;
  typedef logic [6:0] q7_t[$];
  function automatic logic [6:0] fx7(logic [6:0] v);
    ++fxCalls;
    return v;
  endfunction
  function automatic int fxInt(int v);
    ++fxCalls;
    return v;
  endfunction
  function automatic q7_t condFirst(bit s, logic [6:0] v, q7_t q, logic [6:0] d[]);
    return {(s ? fx7(v) : q), d};
  endfunction
  function automatic iq_t condSecond(bit s, int v, iq_t q, int d[]);
    return {d, (s ? fxInt(v) : q)};
  endfunction

  initial begin
    bit s;
    int ex[$];
    logic [6:0] e7[$];
    logic [6:0] d7[];
    int di[];
    bit signed [63:0] e64[];
    bit signed [63:0] f64[2];
    s = 1'($urandom_range(0, 0));
    ex = '{7};
    e7 = '{7'h7f, 7'h7e};
    d7 = '{7'h2};
    di = '{3};
    e64 = '{-64'sd1};
    fxCalls = 0;
    q = {s ? fxInt(5) : ex};
    `checkd(q.size(), 1);
    `checkd(q[0], 7);
    `checkd(fxCalls, 0);
    e7 = condFirst(s, 7'h25, e7, d7);
    `checkd(e7.size(), 3);
    `checkd(e7[0], 7'h7f);
    `checkd(fxCalls, 0);
    q = condSecond(s, 6, ex, di);
    `checkd(q.size(), 2);
    `checkd(q[1], 7);
    `checkd(fxCalls, 0);
    f64 = {(1'b1 ? (s ? 64'(fxInt(-2)) : e64) : e64), 64'sd9};
    `checkd(f64[0], -1);
    `checkd(fxCalls, 0);
    begin
      automatic logic [6:0] fi[3] = {d7, (s ? fx7(7'h11) : d7), 7'h3};
      `checkd(fi[1], 7'h2);
      `checkd(fxCalls, 0);
    end
    // Also as a typed pattern, or beside an element
    q = {s ? iq_t'{fxInt(8)} : ex};
    `checkd(q[0], 7);
    `checkd(fxCalls, 0);
    q = {s ? fxInt(9) : 7};
    `checkd(q[0], 7);
    `checkd(fxCalls, 0);
    // And where selected
    s = 1'($urandom_range(1, 1));
    q = {s ? fxInt(5) : ex};
    `checkd(q[0], 5);
    `checkd(fxCalls, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
