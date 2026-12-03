// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The subroutine calls of a match item ending an operand of a sequence 'and' run at each end
// point of that operand, also where the other operand fails (IEEE 1800-2023 16.11, 16.9.5), here
// of an 'and' that is not at the end of the property, so that its operands are not lowered as
// those of an 'or': followed by a delay, and repeated. Each attempt starts on its own tick, its
// threads reaching the item on distinct ticks, so the counts do not depend on how threads of
// several attempts ending on one tick are merged.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  int tailCalls = 0;
  int repCalls = 0;
  int disCalls = 0;
  int seqCalls[2];
  int tailAt[$];
  int repAt[$];
  int disAt[$];
  int seqAt[2][$];
  function automatic void tailItem();
    ++tailCalls;
    tailAt.push_back(cyc);
  endfunction
  function automatic void repItem();
    ++repCalls;
    repAt.push_back(cyc);
  endfunction
  function automatic void disItem();
    ++disCalls;
    disAt.push_back(cyc);
  endfunction
  function automatic void seqItem(int k);
    ++seqCalls[k];
    seqAt[k].push_back(cyc);
  endfunction

  // Sampled on the tick: attempts on ticks 10 and 20 of the first property, 30 and 40 of the
  // second
  wire go1 = cyc == 10 || cyc == 20;
  wire go2 = cyc == 30 || cyc == 40;
  // Operand 'ma ##1 mb' matches from 10 (ending 11), 20 (ending 21), 30 (ending 31), 32 (ending
  // 33) and 40 (ending 41)
  wire ma = cyc inside {10, 20, 30, 32, 40};
  wire mb = cyc inside {11, 21, 31, 33, 41};
  // 'mc [*2:3]' from 10 has lengths 2 and 3 (10..12); from 20 it fails (mc false on 20). 'mc
  // [*1:2]' from 30 has length 1 only (mc false on 31); from 40 it fails (mc false on 40)
  wire mc = cyc inside {10, 11, 12, 30};
  wire md = 1'b1;
  wire rst = 1'b0;

  // verilator lint_off SIDEEFFECT
  // Attempt 10: the 'and' matches, f runs on 11. Attempt 20: 'mc' fails, f still runs on 21.
  assert property (@(posedge clk) go1 |-> ((ma ##1 (mb, tailItem())) and mc [* 2: 3]) ##1 md)
  else;
  // Attempt 30: the first 'and' matches ending on 31, the later end of its operands, so the
  // second starts on 32, its left operand ending on 33: f runs on 31 and 33, whether or not the
  // second 'and' matches. Attempt 40: the first 'and' fails, its left operand still ending on 41:
  // f runs on 41.
  assert property (@(posedge clk) go2 |-> ((ma ##1 (mb, repItem())) and mc [* 1: 2]) [* 2])
  else;
  // As the last, under a 'disable iff' that never holds (16.12): f runs on 31, 33 and 41
  assert property (@(posedge clk) disable iff (rst)
                   go2 |-> ((ma ##1 (mb, disItem())) and mc [* 1: 2]) [* 2])
  else;
  // Attempt 30: the first 'and' matches ending on 31, so the second, at the end of the
  // property, starts on 32, its left operand ending on 33 though 'mc' fails on 32: seqItem(0)
  // runs on 31 and seqItem(1) on 33. Attempt 40: the first 'and' fails, its left operand ending
  // on 41: seqItem(0) runs on 41, and the second 'and' is not started.
  assert property (@(posedge clk) go2 |-> (((ma ##1 (mb, seqItem(0))) and mc [* 1: 2])
                                           ##1 ((ma ##1 (mb, seqItem(1))) and mc [* 1: 2])))
  else;
  // verilator lint_on SIDEEFFECT

  initial begin
    wait (cyc == 50);
    `checkd(tailCalls, 2);
    `checkd(tailAt[0], 11);
    `checkd(tailAt[1], 21);
    `checkd(repCalls, 3);
    `checkd(repAt[0], 31);
    `checkd(repAt[1], 33);
    `checkd(repAt[2], 41);
    `checkd(disCalls, 3);
    `checkd(disAt[0], 31);
    `checkd(disAt[1], 33);
    `checkd(disAt[2], 41);
    `checkd(seqCalls[0], 2);
    `checkd(seqAt[0][0], 31);
    `checkd(seqAt[0][1], 41);
    `checkd(seqCalls[1], 1);
    `checkd(seqAt[1][0], 33);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
