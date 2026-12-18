// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0


// verilog_format: off
`define stop $stop
`define checkpos(gotv) do if ((gotv) <= 0) begin $write("%%Error: %s:%0d:  got=%0d exp>0\n", `__FILE__,`__LINE__, (gotv)); `stop; end while(0);
// verilog_format: on

module t;
  bit clk = 0;
  int cyc = 0;
  bit a = 0;
  bit b = 0;
  bit e = 1;
  always #5 clk = ~clk;
  always @(negedge clk) begin
    cyc <= cyc + 1;
    a = cyc % 3 == 0;
    e = !(cyc == 40 || cyc == 77);
    b = cyc == 90;
  end

  // An abort over a wait into an always of more ticks than the attempts can tell apart fails
  // where its operand does
  int fails_e1 = 0;
  int fails_e2 = 0;
  assert property (@(posedge clk) sync_reject_on (b) (a [-> 2] |-> always[0: 64] e))
  else begin
    if (cyc == 41) fails_e1 += 1;
    if (cyc == 78) fails_e2 += 1;
  end

  initial begin
    #1200;
    `checkpos(fails_e1);
    `checkpos(fails_e2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
