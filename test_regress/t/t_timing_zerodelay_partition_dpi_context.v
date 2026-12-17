// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A clocked process calling a context DPI import, which calls a DPI export reading a variable
// that code after a #0 writes, reads it before that code runs

module t;
  import "DPI-C" context function int call_get();
  export "DPI-C" function get_v;
  int v = 0;
  function int get_v();
    return v;
  endfunction

  logic clk = 1'b0;
  int seen = -1;
  always @(posedge clk) seen = call_get();
  always @(posedge clk) begin
    #0 v = v + 1;
  end

  initial begin
    for (int n = 1; n <= 4; ++n) begin
      #5 clk = 1'b1;
      #5 clk = 1'b0;
      `checkd(seen, n - 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
