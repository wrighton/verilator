// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Checks fail at the clock at which another process runs $finish

module t;
  bit clk = 0;
  int cyc = 0;

  always #5 clk = ~clk;
  always @(posedge clk) cyc <= cyc + 1;

  always @(posedge clk) if (cyc == 3) $finish;

  always @(posedge clk)
    assert (cyc != 3)
    else $error("Immediate");
  assert property (@(posedge clk) cyc != 3)
  else $error("Concurrent");

  always @(posedge clk) cover (cyc == 1);

  final $display("Final, cyc=%0d", cyc);
endmodule
