// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The condition of a sensitivity calls, through a virtual method, a DPI import with context,
// which calls an export writing what another trigger reads, after a write that trigger saw

module t (
    input clk,
    input warm
);
  int x = 0;
  int n_x = 0;
  int n_clk = 0;

  export "DPI-C" function dpi_write_x;
  function void dpi_write_x();
    x = 17;
  endfunction
  import "DPI-C" context function void dpi_callback();

  class Base;
    virtual function bit check(bit v);
      return v;
    endfunction
  endclass
  class Derived extends Base;
    virtual function bit check(bit v);
      if (v) dpi_callback();
      return v;
    endfunction
  endclass
  Base h;
  initial begin
    automatic Derived d = new;
    h = d;
  end

  always @(posedge warm) x = 3;
  always @(x + 1) n_x += 1;
  // verilator lint_off SIDEEFFECT
  always @(posedge clk iff (h != null && h.check(clk))) n_clk += 1;
  // verilator lint_on SIDEEFFECT

  final begin
    `checkd(x, 17);
    `checkd(n_x, 2);
    `checkd(n_clk, 1);
    $write("*-* All Finished *-*\n");
  end
endmodule
