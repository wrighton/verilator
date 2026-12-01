// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An abort in the consequent of an implication over a sequence of as many booleans as attempt
// groups take, whose condition exceeds them: the merged automaton lowers it, as it notes, which
// passes an attempt apart from the others once, and each attempt a tick passes vacuously on
// (IEEE 1800-2023 16.12.7, 16.12.14, 16.14.1), against a model of it
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  localparam int CYCLES = 100;
  localparam int START = 3;  // The tick of the one attempt
  // The values on the tick of cyc n
  function automatic bit fx(int i, int n);
    return (n + i) % 3 == 0;
  endfunction
  logic [31:0] x;
  always_comb for (int i = 0; i < 32; ++i) x[i] = fx(i, cyc);
  wire a = cyc == START;
  wire r = cyc == CYCLES + 10;  // Not in the evaluation
  int passes = 0, fails = 0;
  assert property (@(posedge clk) a |-> sync_reject_on (r) (x[0] [-> 1] ##1 x[1] [-> 1] ##1
      x[2] [-> 1] ##1 x[3] [-> 1] ##1 x[4] [-> 1] ##1 x[5] [-> 1] ##1 x[6] [-> 1] ##1
      x[7] [-> 1] ##1 x[8] [-> 1] ##1 x[9] [-> 1] ##1 x[10] [-> 1] ##1 x[11] [-> 1] ##1
      x[12] [-> 1] ##1 x[13] [-> 1] ##1 x[14] [-> 1] ##1 x[15] [-> 1] ##1 x[16] [-> 1] ##1
      x[17] [-> 1] ##1 x[18] [-> 1] ##1 x[19] [-> 1] ##1 x[20] [-> 1] ##1 x[21] [-> 1] ##1
      x[22] [-> 1] ##1 x[23] [-> 1] ##1 x[24] [-> 1] ##1 x[25] [-> 1] ##1 x[26] [-> 1] ##1
      x[27] [-> 1] ##1 x[28] [-> 1] ##1 x[29] [-> 1] ##1 x[30] [-> 1] ##1 x[31] [-> 1])) ++passes;
  else ++fails;

  // The sequence of goto repetitions from START matches once, on the tick of the first x[31]
  // after the first x[30] after ... the first x[0] from START (16.9.2, 16.9.6), of each x[i]
  // the first one a tick or more after the one before
  always @(negedge clk) begin
    int endTick;
    if (cyc == CYCLES) begin
      endTick = START;
      while (!fx(0, endTick)) ++endTick;
      for (int i = 1; i < 32; ++i) begin
        ++endTick;
        while (!fx(i, endTick)) ++endTick;
      end
      if (endTick >= CYCLES) $stop;
      // The ticks of cyc 0 to CYCLES - 1 have run their actions: of the attempts started on
      // them, the one passes on endTick, the others vacuously on their start
      `checkd(passes, CYCLES);
      `checkd(fails, 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
