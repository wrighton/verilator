// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Cls;
  int n;
  function int bump(int y);
    ++n;
    return y;
  endfunction
  function int peek(int y);
    return y + n;
  endfunction
endclass

// A match item assigning a value with side effects that the lowering would evaluate other
// than once where an attempt reaches it is unsupported; see t_property_match_item_call for
// those supported. The comments are the calls of 60 ticks of a pseudo-random stimulus, then
// the expected calls.
module t (
    input clk,
    input a,
    input b,
    input int x
);
  int calls = 0;

  function automatic int f(int y);
    ++calls;
    return y;
  endfunction
  function automatic int g(int y);
    return y + 1;
  endfunction
  function automatic void h(int y);
  endfunction
  function automatic int fout(int y, output int o);
    o = y;
    return y;
  endfunction
  function automatic int fref(int y, ref int r);
    r = y;
    return y;
  endfunction
  import "DPI-C" function int dimp(int y);
  import "DPI-C" pure function int dpure(int y);
  Cls obj = new;

  // verilog_format: off
  // Evaluated more than once for an attempt
  property p0;
    int w, o;
    (1, w = f(1)) ##1 b;
  endproperty
  assert property (@(posedge clk) p0);  // 93, 60
  property p1;
    int w, o;
    (1, w = f(1)) ##2 1;
  endproperty
  assert property (@(posedge clk) p1);  // 180, 60
  property p2;
    int w, o;
    (1, w = f(1)) ##0 b;
  endproperty
  assert property (@(posedge clk) p2);  // 92, 60
  property p3;
    int w, o;
    a |-> ((1, w = f(1)) ##1 b);
  endproperty
  assert property (@(posedge clk) p3);  // 29, 17
  property p4;
    int w, o;
    a |=> (1, w = f(1)) ##1 b;
  endproperty
  assert property (@(posedge clk) p4);  // 32, 17
  // Not evaluated, in an antecedent of one tick lowered without it
  property p5;
    int w, o;
    (1, w = f(1)) |=> b;
  endproperty
  assert property (@(posedge clk) p5);  // 0, 60
  // Evaluated also where the boolean of the match item is false
  property p6;
    int w, o;
    (a, w = f(x)) |=> (w >= 0);
  endproperty
  assert property (@(posedge clk) p6);  // 60, 17
  property p7;
    int w, o;
    b ##1 (a, w = f(x)) ##1 (w >= 0);
  endproperty
  assert property (@(posedge clk) p7);  // 49, 9
  property p8;
    int w, o;
    b |-> (a, w = f(x)) ##1 (w >= 0);
  endproperty
  assert property (@(posedge clk) p8);  // 64, 10
  property p9;
    int w, o;
    (b, w = f(1)) and 1;
  endproperty
  assert property (@(posedge clk) p9);  // 60, 30
  property p10;
    int w, o;
    (a, w = f(1)) |-> b;
  endproperty
  assert property (@(posedge clk) p10);  // does not converge
  // Evaluated only after the other operand, or in a process of no clock
  property p11;
    int w, o;
    b and (1, w = f(1));
  endproperty
  assert property (@(posedge clk) p11);  // 32, 60
  property p12;
    int w, o;
    b or (1, w = f(1));
  endproperty
  assert property (@(posedge clk) p12);  // 28, 60
  property p13;
    int w, o;
    (1, w = f(1)) |-> b;
  endproperty
  assert property (@(posedge clk) p13);  // does not converge
  property p14;
    int w, o;
    a and (1, w = f(1));
  endproperty
  assert property (@(posedge clk) p14);  // 17, 60
  property p15;
    int w, o;
    1 or (1, w = f(1));
  endproperty
  assert property (@(posedge clk) p15);  // 0, 60
  // Side effects through a method, a DPI import that is not pure, or arguments
  property p16;
    int w, o;
    (a, w = obj.bump(x)) |=> (w >= 0);
  endproperty
  assert property (@(posedge clk) p16);
  property p17;
    int w, o;
    (a, w = dimp(x)) |=> (w >= 0);
  endproperty
  assert property (@(posedge clk) p17);
  property p18;
    int w, o;
    (a, w = fout(x, o)) |=> (w >= 0);
  endproperty
  assert property (@(posedge clk) p18);
  property p19;
    int w, o;
    (a, w = fref(x, o)) |=> (w >= 0);
  endproperty
  assert property (@(posedge clk) p19);
  // Without side effects, or a subroutine call as a match item, supported
  property p20;
    int w, o;
    (a, w = g(x)) |=> (w != x);
  endproperty
  assert property (@(posedge clk) p20);
  property p21;
    int w, o;
    (a, h(1)) |=> 1;
  endproperty
  assert property (@(posedge clk) p21);
  property p22;
    int w, o;
    (a, w = obj.peek(x)) |=> (w >= 0);
  endproperty
  assert property (@(posedge clk) p22);
  property p23;
    int w, o;
    (a, w = dpure(x)) |=> (w >= 0);
  endproperty
  assert property (@(posedge clk) p23);
  // verilog_format: on
endmodule
