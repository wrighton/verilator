// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Contexts that copy or check a method call that may run an override with side effects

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
  virtual function int idx();
    return 0;
  endfunction
endclass

class Hot extends Base;
  static int hits;
  function int f(int d);
    ++hits;
    return d;
  endfunction
  function int idx();
    ++hits;
    return 0;
  endfunction
endclass

interface bus_if (
    input bit clk
);
  bit w;
  clocking cb @(posedge clk);
    output w;
  endclocking
endinterface

class Obj;
  int v;
  function int val();
    return v;
  endfunction
endclass

module t;
  Base b = new;

  bit clk;
  bus_if buses[2] (.clk);
  virtual bus_if vifs[2];
  always #1 clk = ~clk;

  // Clocking drive through a virtual interface selected by a method call
  initial begin
    vifs[0] = buses[0];
    vifs[1] = buses[1];
    vifs[b.idx()].cb.w <= 1;
  end

  Obj o = new;
  int gets;
  int x;
  int y1;
  int y3;
  int y2;

  function automatic Obj get();
    ++gets;
    return o;
  endfunction

  always @(x + b.g(x) * 0) y1 = x;
  always @(x iff (b.g(x) * 0 == 0)) y3 = x;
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
    // Condition copied into the uniqueness check
    unique if (b.f(x) == x) r = 1;
    else r = 2;
    `checkd(r, 1);
    #1;
    x = 4;
    #1;
    `checkd(y1, 4);
    `checkd(y3, 4);
    #3;
    `checkd(buses[0].w, 1);
    `checkd(y2, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
