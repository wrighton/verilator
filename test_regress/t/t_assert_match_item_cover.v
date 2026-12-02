// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The subroutine calls of a sequence match item of a cover run at each end point of their
// subsequence (IEEE 1800-2023 16.11), also of a cover with no action block and without coverage
// collection: of a cover sequence once for each match it counts (16.14.3). Of a cover property
// of several lengths, the attempts are apart and the item's condition holds on at most one tick
// of the threads of an attempt, so that its count depends neither on how threads ending on one
// tick are counted nor on whether the threads of an attempt go on after its first match. The
// reference counts them from the sampled history of the inputs.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[1] | crc[9];
  wire b = crc[3] | crc[7];
  // An attempt every four ticks at most, b holding only on the second tick of its range
  wire as = a && cyc[1:0] == 0;
  wire bs = b && cyc[1:0] == 2;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  // Set between the clock ticks, so the attempts and calls of the ticks 0 to 200 are counted
  bit done = 0;
  always @(negedge clk) if (cyc > 200) done <= 1;

  int calls[10];
  int hits[5];
  function automatic void fin(int k);
    ++calls[k];
  endfunction
  // One attempt of a1 on tick 2, matching on tick 3, b1 also holding on tick 7 with no thread at
  // the item; and one of g1 on tick 1, after a goto repetition of h1 on ticks 2 and 3, matching
  // on tick 4, k1 also holding on tick 9: each item runs once
  wire a1 = cyc == 2;
  wire b1 = cyc == 3 || cyc == 7;
  wire g1 = cyc == 1;
  wire h1 = cyc == 2 || cyc == 3;
  wire k1 = cyc == 4 || cyc == 9;
  int onceCalls[5];
  int onceHits[2];
  function automatic void once(int k);
    ++onceCalls[k];
  endfunction
  // From a dense stimulus, the threads of the attempts of 'ma ##[0:1] (mb, first())' meet at
  // its item: without a local variable, it runs once a tick a thread is there, the
  // merged-attempt model of the SIDEEFFECT warning, counted to tick 50
  bit ma = 0;
  bit mb = 0;
  int firstCalls = 0;
  function automatic void first();
    ++firstCalls;
  endfunction
  // An item ending an operand of an 'and' whose other operand has matches of several lengths:
  // of an attempt each tick, one thread a tick is at the item
  int andCalls[5];
  function automatic void andItem(int k);
    ++andCalls[k];
  endfunction

  // verilator lint_off SIDEEFFECT
  cover property (@(posedge clk) disable iff (done) a ##1 (b, fin(0)));
  cover property (@(posedge clk) disable iff (done) a ##1 (b, fin(1))) ++hits[0];
  cover sequence (@(posedge clk) disable iff (done) a ##1 (b, fin(2)));
  cover sequence (@(posedge clk) disable iff (done) a ##1 (b, fin(3))) ++hits[1];
  cover property (@(posedge clk) disable iff (done) a |=> (b, fin(4)));
  cover sequence (@(posedge clk) disable iff (done) a ##1 (b, fin(5)) ##0 1);
  // Of a sequence of several lengths
  cover sequence (@(posedge clk) disable iff (done) a ##[1:2] (b, fin(6))) ++hits[2];
  cover sequence (@(posedge clk) disable iff (done) a ##[1:3] (b, fin(7))) ++hits[3];
  cover sequence (@(posedge clk) disable iff (done) a ##[1:2] (b, fin(8)));
  cover sequence (@(posedge clk) disable iff (done) a ##[1:2] b) ++hits[4];
  cover property (@(posedge clk) disable iff (done) as ##[1:3] (bs, fin(9)));
  // After a repetition of several lengths, and after a goto repetition
  cover property (@(posedge clk) a1 [*1:2] ##[1:2] (b1, once(0)));
  cover property (@(posedge clk) a1 [*1:2] ##[1:2] (b1, once(1))) ++onceHits[0];
  cover property (@(posedge clk) g1 ##1 h1 [-> 2] ##[1:2] (k1, once(2)));
  cover property (@(posedge clk) g1 ##1 h1 [-> 2] ##[1:2] (k1, once(3))) ++onceHits[1];
  assert property (@(posedge clk) g1 ##1 h1 [-> 2] ##[1:2] (k1, once(4)))
  else;
  assert property (@(posedge clk) ma ##[0:1] (mb, first()))
  else;
  assert property (@(posedge clk) (1 ##1 (mb, andItem(0))) and ma [* 1: 2])
  else;
  assert property (@(posedge clk) disable iff (cyc < 0) (1 ##1 (mb, andItem(1))) and ma [* 1: 2])
  else;
  assert property (@(posedge clk) (ma ##1 (mb, andItem(2))) and ma [* 1: 3])
  else;
  // The end of the operand after a delay of two ticks, also as the right operand
  cover property (@(posedge clk) (ma ##2 (mb, andItem(3))) and ma [* 1: 2]);
  cover property (@(posedge clk) ma [* 1: 2] and (ma ##2 (mb, andItem(4))));
  // verilator lint_on SIDEEFFECT

  // Reference: the attempts of 'a ##1 b', the matches of 'a ##[1:2] b', 'a ##[1:3] b' and
  // 'as ##[1:3] bs'
  int attempts_ab = 0, matches_12 = 0, matches_13 = 0, matches_s13 = 0;
  bit [3:0] ha = 0;
  bit [3:0] has = 0;
  always @(posedge clk) begin
    if (!done && b) begin
      attempts_ab += int'(ha[0]);
      matches_12 += int'(ha[0]) + int'(ha[1]);
      matches_13 += int'(ha[0]) + int'(ha[1]) + int'(ha[2]);
    end
    if (!done && bs) matches_s13 += int'(has[2:0] != 0);
    ha = {ha[2:0], a};
    has = {has[2:0], as};
  end
  int mergedFirst = 0;
  int reachedAnd = 0;
  int reachedAndMa = 0;
  int reachedAndMa2 = 0;
  bit ppma = 0;
  bit pma = 0;
  always @(posedge clk) begin
    if (mb && (ma || pma)) ++mergedFirst;
    if (mb && cyc > 0) ++reachedAnd;
    if (mb && pma) ++reachedAndMa;
    if (mb && ppma) ++reachedAndMa2;
    ppma = pma;
    pma = ma;
    ma <= cyc % 2 == 0 || cyc % 5 == 1;
    mb <= cyc % 3 != 1;
  end
  always @(negedge clk) begin
    if (cyc == 50) begin
      `checkd(firstCalls, mergedFirst);
      `checkd(mergedFirst, 33);
      `checkd(andCalls[0], reachedAnd);
      `checkd(andCalls[1], reachedAnd);
      `checkd(reachedAnd, 33);
      `checkd(andCalls[2], reachedAndMa);
      `checkd(reachedAndMa, 20);
      `checkd(andCalls[3], reachedAndMa2);
      `checkd(andCalls[4], reachedAndMa2);
      `checkd(reachedAndMa2, 19);
    end
  end

  initial begin
    repeat (212) @(negedge clk);
    for (int i = 0; i < 6; ++i) `checkd(calls[i], attempts_ab);
    `checkd(hits[0], attempts_ab);
    `checkd(hits[1], attempts_ab);
    `checkd(calls[6], matches_12);
    `checkd(hits[2], matches_12);
    `checkd(calls[7], matches_13);
    `checkd(hits[3], matches_13);
    `checkd(calls[8], matches_12);
    `checkd(hits[4], matches_12);
    `checkd(calls[9], matches_s13);
    for (int i = 0; i < 5; ++i) `checkd(onceCalls[i], 1);
    `checkd(onceHits[0], 1);
    `checkd(onceHits[1], 1);
    // The counts of the reference on this stimulus
    `checkd(attempts_ab, 111);
    `checkd(matches_12, 232);
    `checkd(matches_13, 340);
    `checkd(matches_s13, 34);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
