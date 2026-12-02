// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A property 'or' of implications of booleans after ranged delays whose automaton, of more states
// than attempt groups take, merges to fewer, as of the same operands, passes and fails each
// attempt once (IEEE 1800-2023 16.12.4, 16.12.7, 16.14.1), against a model of the attempts
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  localparam int CYCLES = 100;
  // The values on the tick of cyc n
  function automatic bit fx(int n);
    return n % 11 < 8;
  endfunction
  function automatic bit fen(int n);
    return n % 4 == 1;
  endfunction
  wire x = fx(cyc), en = fen(cyc);
  int passes = 0, fails = 0;
  assert property (@(posedge clk) (##[0:15] x |-> x throughout en [-> 1])
      or (##[0:15] x |-> x throughout en [-> 1])) ++passes;
  else ++fails;

  // An attempt started on tick k has an obligation of x throughout en [-> 1] on each tick t of k
  // to k + 15 x holds on (16.12.7): x on each tick from t to the first en (16.9.9, 16.9.2); it
  // fails on the first tick an obligation fails, and passes as the last obligation and the range
  // end, vacuously without an obligation; the 'or' of the same operand is its outcome, on the
  // same tick (16.12.4)
  always @(negedge clk) begin
    int expPasses, expFails, failTick, endTick, u;
    if (cyc == CYCLES) begin
      expPasses = 0;
      expFails = 0;
      // The ticks of cyc 0 to CYCLES - 1 have run their actions
      for (int k = 0; k < CYCLES; ++k) begin
        failTick = -1;
        endTick = k + 15;
        for (int t = k; t <= k + 15; ++t) begin
          if (!fx(t)) continue;
          u = t;
          while (fx(u) && !fen(u)) ++u;
          if (!fx(u)) begin
            if (failTick < 0 || u < failTick) failTick = u;
          end else if (u > endTick) begin
            endTick = u;
          end
        end
        if (failTick >= 0) begin
          if (failTick < CYCLES) ++expFails;
        end else if (endTick < CYCLES) begin
          ++expPasses;
        end
      end
      `checkd(passes, expPasses);
      `checkd(fails, expFails);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
