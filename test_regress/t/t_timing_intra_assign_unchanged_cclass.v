// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%0x exp='h%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

`timescale 1ns / 1ps

// A nonblocking assignment with an intra-assignment delay updating its target, which C++ code in
// a class writes between its updates: each update overwrites that value

module t;
  logic clk = 1'b0;
  always #5 clk = ~clk;
  int cyc = 0;
  logic [6:0] d = 7'd0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    if (cyc == 2) d <= 7'd11;
  end
  logic [6:0] q = 7'd0;
  always @(posedge clk) q <= #1 d;
`ifdef VERILATOR
  class Poke;
    static function void poke();
      $c(q, " = 22;");
    endfunction
  endclass
  initial #63 Poke::poke();
`endif
  always @(negedge clk) begin
    if (cyc > 3) `checkh(q, 7'd11);
    if (cyc == 10) begin
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
