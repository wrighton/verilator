// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill ends the attempts executing when it is called, and not an attempt starting
// after it, at the next clock event (IEEE 1800-2023 20.11). Attempts start at ticks K-1 and K,
// killed between them, or with KILL_ACTION on the edge of the second after it is evaluated.
module t (
    input clk
);
  localparam int K = 5;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  wire a = cyc == K - 1 || cyc == K;
  int pass_n = 0, fail_n = 0, range_n = 0, and_n = 0, not_n = 0, cpass_n = 0, cnot_n = 0;
  int seq_fail_n = 0;
  assert property (@(posedge clk) a |-> ##2 1'b1) ++pass_n;
  assert property (@(posedge clk) a |-> ##2 1'b0)
  else ++fail_n;
  assert property (@(posedge clk) a |-> ##[2:3] cyc == K + 3) ++range_n;
  else;
  // An 'and' of sequences ending on different ticks
  assert property (@(posedge clk) a |-> (##1 1'b1) and (##2 1'b1)) ++and_n;
  // A property operator over the consequent
  assert property (@(posedge clk) a |-> not (##2 1'b0)) ++not_n;
  // Test: attempts on every tick, with no input changing at the kill
  assert property (@(posedge clk) 1'b1 |-> ##2 1'b1) ++cpass_n;
  assert property (@(posedge clk) 1'b1 |-> not (##2 1'b0)) ++cnot_n;
  assert property (@(posedge clk) not (1'b1 ##1 1'b1))
  else ++seq_fail_n;
  // Attempts at ticks K-2 and K of an 'and' whose first operand matches only for the first
  wire b = cyc == K - 2 || cyc == K;
  int and_pass_n = 0, and_fail_n = 0;
  assert property (@(posedge clk) b |-> (##1 cyc == K - 1) and (##3 1'b1)) ++and_pass_n;
  else ++and_fail_n;
  initial $assertvacuousoff;
  task automatic kill();
    $assertkill;
    $asserton;
  endtask
`ifdef KILL_ACTION
  // A kill by a procedure on that edge, before the assertions are evaluated in the Observed
  // region, is not ordered against their evaluation.
  assert property (@(posedge clk) cyc != K)
  else begin
    $assertkill;
    $asserton;
  end
`else
  always @(negedge clk) if (cyc == K) kill();
`endif

  always @(negedge clk) begin
    if (cyc == 12) begin
`ifdef KILL_ACTION
      // Both attempts execute at the kill
      `checkd(pass_n, 0);
      `checkd(fail_n, 0);
      `checkd(range_n, 0);
      `checkd(and_n, 0);
      `checkd(not_n, 0);
      // Of the attempts of ticks 0 to 9, those of ticks K-1 and K are in flight at the kill
      `checkd(cpass_n, 8);
      `checkd(cnot_n, 8);
      // Of those of ticks 0 to 10, that of tick K is
      `checkd(seq_fail_n, 10);
      `checkd(and_pass_n, 0);
      `checkd(and_fail_n, 0);
`else
      // Only the attempt of tick K runs, then passes, fails or passes at its last tick
      `checkd(pass_n, 1);
      `checkd(fail_n, 1);
      `checkd(range_n, 1);
      `checkd(and_n, 1);
      `checkd(not_n, 1);
      // Of the attempts of ticks 0 to 9, those of ticks K-2 and K-1 are in flight at the kill
      `checkd(cpass_n, 8);
      `checkd(cnot_n, 8);
      // Of those of ticks 0 to 10, that of tick K-1 is
      `checkd(seq_fail_n, 10);
      // The attempt of tick K fails on the next, as its first operand does
      `checkd(and_pass_n, 0);
      `checkd(and_fail_n, 1);
`endif
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
