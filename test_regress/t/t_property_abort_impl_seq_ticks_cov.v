// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// An abort over an implication in the consequent of an implication whose antecedent is a fixed
// delay before what is not booleans in fixed delays, as an intersect or a ranged delay, which
// does not join the antecedent under the abort, passes or fails each attempt once, of attempts
// apart (IEEE 1800-2023 16.12.7, 16.12.14, 16.14.1), against a model of the attempts: on a tick
// in its evaluation r holds on, from its start, the abort fails it. (Of the ranged delay, the
// merged automaton lowers it, which counts the passes once a tick, also of an attempt ending
// with a vacuous one, so only its failures are checked.)
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  localparam int CYCLES = 120;
  localparam int N = 2;  // Properties
  // The values on the tick of cyc n
  function automatic bit fa(int n);
    return n % 12 == 0;  // Attempts apart, each ending in fewer than 12 ticks
  endfunction
  function automatic bit fb(int n);
    return n % 4 == 3;
  endfunction
  function automatic bit fc(int n);
    return n % 3 != 2;
  endfunction
  function automatic bit fd(int n);
    return n % 7 != 4;
  endfunction
  function automatic bit fe(int n);
    return n % 5 != 0;
  endfunction
  function automatic bit fr(int n);
    return n % 7 == 2;
  endfunction
  wire a = fa(cyc), b = fb(cyc), c = fc(cyc), d = fd(cyc), e = fe(cyc), r = fr(cyc);
  int passes = 0, fails[N];
  assert property (@(posedge clk) a |-> sync_reject_on (r) ((c ##1 (d ##1 (c intersect e)))
      |-> b [-> 1])) ++passes;
  else ++fails[0];
  assert property (@(posedge clk) a |-> sync_reject_on (r) ((c ##1 (d ##1 (c ##[1:2] e)))
      |-> b [-> 1])) else ++fails[1];

  // The first tick from n b holds on
  function automatic int firstB(int n);
    while (!fb(n)) ++n;
    return n;
  endfunction
  // The tick an attempt of the operand of the abort of property p started on tick k ends on:
  // where its antecedent has no match, vacuous, or where each obligation of b [-> 1] from a
  // match of it has matched (16.9.2, 16.12.7)
  function automatic int endOf(int p, int k);
    if (!fc(k)) return k;
    if (!fd(k + 1)) return k + 1;
    if (!fc(k + 2)) return k + 2;
    if (p == 0) return fe(k + 2) ? firstB(k + 2) : k + 2;
    if (fe(k + 4)) return firstB(k + 4);
    if (fe(k + 3)) return firstB(k + 3) > k + 4 ? firstB(k + 3) : k + 4;
    return k + 4;
  endfunction
  always @(negedge clk) begin
    int expPasses, expFails, endTick;
    bit failed;
    if (cyc == CYCLES) begin
      for (int p = 0; p < N; ++p) begin
        expPasses = 0;
        expFails = 0;
        // The ticks of cyc 0 to CYCLES - 1 have run their actions
        for (int k = 0; k < CYCLES; ++k) begin
          failed = 0;
          if (!fa(k)) begin
            ++expPasses;
            continue;
          end
          endTick = endOf(p, k);
          for (int t = k; t <= endTick && t < CYCLES; ++t) begin
            if (fr(t)) begin
              failed = 1;
              break;
            end
          end
          if (failed) ++expFails;
          else if (endTick < CYCLES) ++expPasses;
        end
        if (p == 0) `checkd(passes, expPasses);
        `checkd(fails[p], expFails);
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
