// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An event expression calling a method that may run an override with side effects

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
  function int r(int d);
    return d <= 0 ? 0 : 1 + r(d - 1);
  endfunction
  function int gr(int d);
    return f(r(d));
  endfunction
endclass

class Hot extends Base;
  static int hits;
  function int f(int d);
    ++hits;
    return d;
  endfunction
endclass

module t (
    input clk
);
  Base b = new;
  int cyc;
  int x;
  int y;
  int z;

  // A call of the method in procedural code first
  initial if (b.g(1) != 1) `stop;
  initial if (b.gr(1) != 1) `stop;
  always @(x + b.g(x)) y = x;
  always @(x + b.gr(x)) z = x;

  always @(posedge clk) begin
    ++cyc;
    x <= cyc;
    if (cyc == 5) begin
      `checkd(y, 4);
      `checkd(z, 4);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
