// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill a process calls woken by an assignment of an action of a concurrent assertion
// runs after the Reactive region of that action (IEEE 1800-2023 4.4), so ends the attempts of its
// tick (IEEE 1800-2023 20.11)

module t;
  logic clk = 0;
  logic go = 0;
  logic go2 = 0;
  int n = 0;
  int fails = 0;
  assert property (@(posedge clk) n != 1)
  else go = 1;
  always @(posedge go) begin
    $assertkill;
    $asserton;
  end
  assert property (@(posedge clk) n != 3)
  else go2 = 1;
  always_comb
    if (go2) begin
      $assertkill;
      $asserton;
    end
  // Each fails on the tick after its start, unless the kill ends it
  assert property (@(posedge clk) n == 1 |=> 1'b0)
  else ++fails;
  assert property (@(posedge clk) n == 3 |=> 1'b0)
  else ++fails;

  initial begin
    $assertvacuousoff;
    for (n = 1; n <= 5; ++n) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    `checkd(fails, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
