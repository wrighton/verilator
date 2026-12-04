// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Methods writing a member with a non-blocking assignment, called, directly and through a virtual
// call, from the action of a concurrent assertion, which runs in the reactive region

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Base;
  int n;
  virtual function void bump();
    n <= n + 1;
  endfunction
endclass

class Derived extends Base;
  virtual function void bump();
    n <= n + 2;
  endfunction
endclass

module t (
    input clk
);
  Base b;
  Base d;
  int cyc = 0;

  initial begin
    Derived dd;
    b = new;
    dd = new;
    d = dd;
  end

  always @(posedge clk) begin
    cyc <= cyc + 1;
    // The actions of the 10 edges before this one have run
    if (cyc == 10) begin
      `checkd(b.n, 10);
      `checkd(d.n, 20);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end

  assert property (@(posedge clk) cyc < 100) begin
    b.bump();
    d.bump();
  end
endmodule
