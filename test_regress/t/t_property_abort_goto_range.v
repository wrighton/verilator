// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A goto repetition range ending a property decides each attempt at its minimum count, the first
// match (IEEE 1800-2023 16.9.2, 16.12.2), so an abort fails exactly the attempts that have not
// matched yet (16.12.14), on each abort tick. The checks are the failing attempts, from a model.
module t;
  bit clk = 0;
  int cyc = 0;
  bit b = 0;
  bit [15:0] abrt = 0;
  int fail_range[16];
  int fail_one[16];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    b <= cyc[1];
    for (int k = 2; k <= 15; ++k) abrt[k] <= cyc == k;
  end
  for (genvar k = 2; k <= 15; ++k) begin : g_abort
    assert property (@(posedge clk) sync_reject_on (abrt[k]) (b [-> 3:5]))
    else ++fail_range[k];
    assert property (@(posedge clk) sync_reject_on (abrt[k]) (b [-> 3]))
    else ++fail_one[k];
  end
  initial begin
    // Attempts not yet at their third b when the abort samples true
    automatic int exp[16] = '{0, 0, 4, 5, 6, 7, 8, 5, 5, 6, 7, 5, 5, 6, 7, 5};
    repeat (40) #5 clk = ~clk;
    for (int k = 2; k <= 15; ++k) begin
      `checkd(fail_range[k], exp[k]);
      `checkd(fail_one[k], exp[k]);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
