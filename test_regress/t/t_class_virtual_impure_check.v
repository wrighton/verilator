// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A virtual call whose override has side effects, in contexts that check for side effects

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Base;
  virtual function int f(int d);
    return d;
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
  Base b;
  Hot h;
  int cyc;
  int x;
  int y;

  initial begin
    h = new;
    b = h;
  end

  // Sensitivity list calling the method
  always @(b.f(x)) y = x;

  // Default disable condition copied into each assertion
  default clocking @(posedge clk);
  endclocking
  default disable iff (b == null || b.f(cyc) < 0);
  a1 : assert property (cyc >= 0);
  a2 : assert property (cyc < 100);

  always @(posedge clk) begin
    ++cyc;
    x <= cyc;
    if (cyc == 5) begin
      `checkd(y, 4);
      if (Hot::hits == 0) `stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
