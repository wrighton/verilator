// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An assertion control called by a process of the edge of a tick applies from that tick, for an
// assertion whose attempts are kept for the end (IEEE 1800-2023 20.11)

module t (
    input clk
);
  int cyc = 0;
  bit a = 1;
  int fails[12];
  always @(posedge clk) cyc <= cyc + 1;

  // Each attempt fails on the tick after its start
  assert property (@(posedge clk) not (nexttime a))
  else if (cyc < 12) fails[cyc] = fails[cyc] + 1;

  always @(posedge clk) begin
    if (cyc == 2) $assertoff;
    if (cyc == 5) $asserton;
  end

  always @(negedge clk) begin
    if (cyc == 10) begin
      // An attempt of each tick fails on the next, of none from the $assertoff to the $asserton
      for (int i = 0; i < 10; ++i) `checkd(fails[i], (i < 2 || (i >= 4 && i <= 6)) ? 0 : 1);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
