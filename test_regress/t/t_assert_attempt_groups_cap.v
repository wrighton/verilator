// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The attempts of a property in flight are in more states than kept apart, which a warning
// reports once; from then on they are not told apart, so each tick passes or fails at most once

module t (
    input clk
);
  int cyc = 0;
  bit [31:0] lfsr = 32'h1;
  logic a = 0, c = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    lfsr <= {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
    a <= lfsr[0];
    c <= lfsr[5] & lfsr[9] & lfsr[13];
  end

  int passes = 0, fails = 0, tick_passes = 0, tick_fails = 0;
  int passes_before = 0, many_after = 0;
  assert property (@(posedge clk) c [= 1:60] |-> a [-> 1:30] ##1 c [-> 30]) begin
    ++passes;
    ++tick_passes;
  end
  else begin
    ++fails;
    ++tick_fails;
  end

  // Also with the consequent under an accept_on: on a tick its condition holds, every obligation
  // in flight is accepted, a vacuous success (IEEE 1800-2023 16.12.14), so once the attempts are
  // not told apart the tick passes once and does not fail. Its consequent being weak, the
  // property never fails.
  wire f = cyc == 700 || cyc == 1300;
  int acc_passes = 0, acc_fails = 0, acc_accepted = 0;
  int acc_tick_passes = 0, acc_tick_fails = 0;
  bit acc_tick = 0;
  always @(posedge clk) acc_tick <= f;
  assert property (@(posedge clk) c [= 1:60] |-> sync_accept_on (f) (a [-> 1:30] ##1 c [-> 30]))
  begin
    ++acc_passes;
    ++acc_tick_passes;
  end
  else begin
    ++acc_fails;
    ++acc_tick_fails;
  end

  // Also a cover sequence of a repetition of no upper bound, whose attempts each stay in flight:
  // it counts each match of each attempt (16.14.3), so its pass statement runs once for each,
  // until the warning on cycle 710; from then on once on a tick any attempt matches. exp_matches
  // counts the attempts matching on a tick: one matches where c holds a multiple of 40 ticks
  // plus one after one of its first three a.
  int cov_tick_passes = 0;
  cover sequence (@(posedge clk) a [-> 1: 3] ##1 (1'b1 [* 40]) [+] ##1 c) cov_tick_passes++;
  int a_ticks[$];
  int exp_matches = 0;
  always @(posedge clk) begin
    automatic int n = 0;
    if (a) a_ticks.push_back(cyc);
    if (c) begin
      for (int i = 0; i < a_ticks.size(); ++i) begin
        for (int k = i; k < i + 3 && k < a_ticks.size(); ++k) begin
          if (cyc - a_ticks[k] > 40 && (cyc - a_ticks[k] - 1) % 40 == 0) begin
            // The attempts whose first a is the i-th
            n += a_ticks[i] - (i == 0 ? -1 : a_ticks[i-1]);
            break;
          end
        end
      end
    end
    exp_matches <= n;
  end
  int cov_many_after = 0;

  // The warning comes on cycle 530
  always @(negedge clk) begin
    if (cyc < 530) passes_before += tick_passes;
    else if (tick_passes > 1 || tick_fails > 1) ++many_after;
    tick_passes = 0;
    tick_fails = 0;
    if (acc_tick) begin
      `checkd(acc_tick_passes, 1);
      `checkd(acc_tick_fails, 0);
      ++acc_accepted;
    end
    acc_tick_passes = 0;
    acc_tick_fails = 0;
    if (cyc <= 710) begin
      `checkd(cov_tick_passes, exp_matches);
    end
    else begin
      `checkd(cov_tick_passes, int'(exp_matches != 0));
      if (exp_matches > 1) cov_many_after++;
    end
    cov_tick_passes = 0;
    if (cyc == 2000) begin
      `checkd(passes_before, 0);
      `checkd(many_after, 0);
      `checkd(passes, 7);
      `checkd(fails, 0);
      `checkd(acc_accepted, 2);
      `checkd(acc_fails, 0);
      `checkd(cov_many_after, 167);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
