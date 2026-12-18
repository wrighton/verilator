// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Event expressions calling methods that may run an override with side effects

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Base;
  virtual function int f(int d);
    return d;
  endfunction
  function int g(int d);
    return f(d);
  endfunction
endclass

class Hot extends Base;
  static int hits;
  function int f(int d);
    ++hits;
    return d;
  endfunction
endclass

class Obj;
  int v;
  function int val();
    return v;
  endfunction
endclass

module t;
  Base b = new;
  Obj o = new;
  int gets;
  int x;
  int y1;
  int y2;

  function automatic Obj get();
    ++gets;
    return o;
  endfunction

  always @(x + b.g(x) * 0) y1 = x;
  always @(x + get().val() * 0) y2 = x;

  initial begin
    Base bh;
    Hot h;
    int r;
    h = new;
    bh = h;
    r = bh.g(x) * 0;
    `checkd(r, 0);
    `checkd(Hot::hits, 1);
    #1;
    x = 4;
    #1;
    `checkd(y1, 4);
    `checkd(y2, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
