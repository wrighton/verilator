// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill only a task an action of a concurrent assertion calls calls runs in the Reactive
// region (IEEE 1800-2023 4.4), so ends the attempt of its tick (IEEE 1800-2023 20.11)

module t;
  logic clk = 0;
  int n = 0;
  int fails = 0;
  task automatic zap;
    $assertkill;
    $asserton;
  endtask

  assert property (@(posedge clk) n != 1)
  else zap();
  // Fails on the second tick, unless killed
  assert property (@(posedge clk) n == 1 |=> 1'b0)
  else ++fails;

  initial begin
    for (n = 1; n <= 3; ++n) begin
      #5 clk = 1;
      #5 clk = 0;
    end
    `checkd(fails, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
