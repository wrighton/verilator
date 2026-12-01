// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An accept_on accepting attempts waiting in a range runs the pass action for each, as do the
// attempts completing together in the range, also under a reject_on
// (IEEE 1800-2023 16.12.14, 16.14.1).

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  // The attempts of ticks 0 and 1 wait for a in the range when r accepts them on tick 2, with
  // the attempt starting there; the attempt of tick 3 passes vacuously
  wire e = cyc < 2;
  wire b = cyc < 2;
  wire a = 0;
  wire r = cyc == 2;
  int passes = 0;
  int seqPasses = 0;
  assert property (@(posedge clk) accept_on (r) (e |-> (b ##[1:2] a))) ++passes;
  else;
  assert property (@(posedge clk) sync_accept_on (r) (b ##[1:2] a)) ++seqPasses;
  else;

  // The attempts of ticks 0 and 1 both complete on tick 2, where r2 does not hold; those of
  // ticks 2 and 3 pass vacuously
  wire a2 = cyc == 2;
  bit r2 = 0;
  int completedPasses = 0;
  int seqCompletedPasses = 0;
  assert property (@(posedge clk) accept_on (r2) (e |-> (b ##[1:2] a2))) ++completedPasses;
  else;
  assert property (@(posedge clk) sync_accept_on (r2) (b ##[1:2] a2)) ++seqCompletedPasses;
  else;
  int rejectCompletedPasses = 0;
  int seqRejectCompletedPasses = 0;
  assert property (@(posedge clk) reject_on (r2) (e |-> (b ##[1:2] a2))) ++rejectCompletedPasses;
  else;
  assert property (@(posedge clk) sync_reject_on (r2) (b ##[1:2] a2)) ++seqRejectCompletedPasses;
  else;

  initial begin
    repeat (4) @(posedge clk);
    @(negedge clk);
    `checkd(passes, 4);
    // The attempts of ticks 0 to 2, accepted on tick 2
    `checkd(seqPasses, 3);
    `checkd(completedPasses, 4);
    `checkd(seqCompletedPasses, 2);
    `checkd(rejectCompletedPasses, 4);
    `checkd(seqRejectCompletedPasses, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
