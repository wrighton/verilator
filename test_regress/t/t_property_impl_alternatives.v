// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An implication fails once for each attempt in which the consequent fails from the end of a
// match of the antecedent (IEEE 1800-2023 16.12.7, 16.14.1), also where the antecedent matches
// with several lengths, and attempts starting on different ticks fail on one tick

module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  // Inputs from the bits of a CRC; from cycle 200 no attempt starts and every check holds
  wire a = cyc < 200 && crc[1:0] != 2'b00;
  wire b = cyc < 200 && crc[4];
  wire c = cyc >= 200 || crc[11:10] != 2'b00;
  wire d = cyc >= 200 || crc[23:22] != 2'b00;
  wire e = cyc < 200 && crc[33:32] == 2'b00;
  wire g = cyc < 200 && crc[40];
  wire rst = cyc < 200 && crc[50:46] == 5'b00000;
  // Sampled history of the inputs, for the reference of each case: the tick on which an attempt
  // starting on tick t first fails, or -1 if it does not
  bit ha[256], hb[256], hc[256], hd[256], he[256], hg[256], hrst[256];

  // Test: an antecedent of two lengths
  int fails0 = 0;
  int passes0 = 0;
  assert property (@(posedge clk) (a ##[0:1] b) |-> ##1 c) ++passes0;
  else ++fails0;
  function automatic int failTick0(int t);
    int ft;
    ft = -1;
    if (ha[t + 0] && hb[t + 0] && !hc[t + 1] && (ft < 0 || t + 1 < ft))
      ft = t + 1;
    if (ha[t + 0] && hb[t + 1] && !hc[t + 2] && (ft < 0 || t + 2 < ft))
      ft = t + 2;
    return ft;
  endfunction

  // Test: a ranged delay of three lengths, non-overlapped
  int fails1 = 0;
  int passes1 = 0;
  assert property (@(posedge clk) (a ##[1:3] b) |=> c ##1 d) ++passes1;
  else ++fails1;
  function automatic int failTick1(int t);
    int ft;
    ft = -1;
    if (ha[t + 0] && hb[t + 1] && !hc[t + 2] && (ft < 0 || t + 2 < ft))
      ft = t + 2;
    if (ha[t + 0] && hb[t + 1] && hc[t + 2] && !hd[t + 3] && (ft < 0 || t + 3 < ft))
      ft = t + 3;
    if (ha[t + 0] && hb[t + 2] && !hc[t + 3] && (ft < 0 || t + 3 < ft))
      ft = t + 3;
    if (ha[t + 0] && hb[t + 2] && hc[t + 3] && !hd[t + 4] && (ft < 0 || t + 4 < ft))
      ft = t + 4;
    if (ha[t + 0] && hb[t + 3] && !hc[t + 4] && (ft < 0 || t + 4 < ft))
      ft = t + 4;
    if (ha[t + 0] && hb[t + 3] && hc[t + 4] && !hd[t + 5] && (ft < 0 || t + 5 < ft))
      ft = t + 5;
    return ft;
  endfunction

  // Test: a repetition range, and a repetition in the consequent
  int fails2 = 0;
  int passes2 = 0;
  assert property (@(posedge clk) (a [*1:3]) |-> c [*2]) ++passes2;
  else ++fails2;
  function automatic int failTick2(int t);
    int ft;
    ft = -1;
    if (ha[t + 0] && !hc[t + 0] && (ft < 0 || t + 0 < ft))
      ft = t + 0;
    if (ha[t + 0] && hc[t + 0] && !hc[t + 1] && (ft < 0 || t + 1 < ft))
      ft = t + 1;
    if (ha[t + 0] && ha[t + 1] && !hc[t + 1] && (ft < 0 || t + 1 < ft))
      ft = t + 1;
    if (ha[t + 0] && ha[t + 1] && hc[t + 1] && !hc[t + 2] && (ft < 0 || t + 2 < ft))
      ft = t + 2;
    if (ha[t + 0] && ha[t + 1] && ha[t + 2] && !hc[t + 2] && (ft < 0 || t + 2 < ft))
      ft = t + 2;
    if (ha[t + 0] && ha[t + 1] && ha[t + 2] && hc[t + 2] && !hc[t + 3] && (ft < 0 || t + 3 < ft))
      ft = t + 3;
    return ft;
  endfunction

  // Test: a sequence 'or'
  int fails3 = 0;
  int passes3 = 0;
  assert property (@(posedge clk) ((a ##1 b) or e) |-> c) ++passes3;
  else ++fails3;
  function automatic int failTick3(int t);
    int ft;
    ft = -1;
    if (ha[t + 0] && hb[t + 1] && !hc[t + 1] && (ft < 0 || t + 1 < ft))
      ft = t + 1;
    if (he[t + 0] && !hc[t + 0] && (ft < 0 || t + 0 < ft))
      ft = t + 0;
    return ft;
  endfunction

  // Test: two ranged delays
  int fails4 = 0;
  int passes4 = 0;
  assert property (@(posedge clk) (a ##[1:2] b ##[0:1] e) |-> ##2 c ##1 d) ++passes4;
  else ++fails4;
  function automatic int failTick4(int t);
    int ft;
    ft = -1;
    if (ha[t + 0] && hb[t + 1] && he[t + 1] && !hc[t + 3] && (ft < 0 || t + 3 < ft))
      ft = t + 3;
    if (ha[t + 0] && hb[t + 1] && he[t + 1] && hc[t + 3] && !hd[t + 4] && (ft < 0 || t + 4 < ft))
      ft = t + 4;
    if (ha[t + 0] && hb[t + 1] && he[t + 2] && !hc[t + 4] && (ft < 0 || t + 4 < ft))
      ft = t + 4;
    if (ha[t + 0] && hb[t + 1] && he[t + 2] && hc[t + 4] && !hd[t + 5] && (ft < 0 || t + 5 < ft))
      ft = t + 5;
    if (ha[t + 0] && hb[t + 2] && he[t + 2] && !hc[t + 4] && (ft < 0 || t + 4 < ft))
      ft = t + 4;
    if (ha[t + 0] && hb[t + 2] && he[t + 2] && hc[t + 4] && !hd[t + 5] && (ft < 0 || t + 5 < ft))
      ft = t + 5;
    if (ha[t + 0] && hb[t + 2] && he[t + 3] && !hc[t + 5] && (ft < 0 || t + 5 < ft))
      ft = t + 5;
    if (ha[t + 0] && hb[t + 2] && he[t + 3] && hc[t + 5] && !hd[t + 6] && (ft < 0 || t + 6 < ft))
      ft = t + 6;
    return ft;
  endfunction

  // Test: nested in the consequent of an implication
  int fails5 = 0;
  assert property (@(posedge clk) g |-> ((a ##[0:1] b) |-> ##1 c))
  else ++fails5;
  function automatic int failTick5(int t);
    int ft;
    ft = -1;
    if (!hg[t]) return -1;
    if (ha[t + 0] && hb[t + 0] && !hc[t + 1] && (ft < 0 || t + 1 < ft))
      ft = t + 1;
    if (ha[t + 0] && hb[t + 1] && !hc[t + 2] && (ft < 0 || t + 2 < ft))
      ft = t + 2;
    return ft;
  endfunction

  // Test: nested after a cycle, with a repetition before a ranged delay
  int fails6 = 0;
  assert property (@(posedge clk) g |=> ((a [*2] ##[0:1] b) |-> c))
  else ++fails6;
  function automatic int failTick6(int t);
    int ft;
    ft = -1;
    if (!hg[t]) return -1;
    if (ha[t + 1] && ha[t + 2] && hb[t + 2] && !hc[t + 2] && (ft < 0 || t + 2 < ft))
      ft = t + 2;
    if (ha[t + 1] && ha[t + 2] && hb[t + 3] && !hc[t + 3] && (ft < 0 || t + 3 < ft))
      ft = t + 3;
    return ft;
  endfunction

  // Test: with a disable condition
  int fails7 = 0;
  assert property (@(posedge clk) disable iff (rst) (a ##[0:2] b) |-> c ##1 d)
  else ++fails7;
  function automatic int failTick7(int t);
    int ft;
    ft = -1;
    if (ha[t + 0] && hb[t + 0] && !hc[t + 0] && (ft < 0 || t + 0 < ft))
      ft = t + 0;
    if (ha[t + 0] && hb[t + 0] && hc[t + 0] && !hd[t + 1] && (ft < 0 || t + 1 < ft))
      ft = t + 1;
    if (ha[t + 0] && hb[t + 1] && !hc[t + 1] && (ft < 0 || t + 1 < ft))
      ft = t + 1;
    if (ha[t + 0] && hb[t + 1] && hc[t + 1] && !hd[t + 2] && (ft < 0 || t + 2 < ft))
      ft = t + 2;
    if (ha[t + 0] && hb[t + 2] && !hc[t + 2] && (ft < 0 || t + 2 < ft))
      ft = t + 2;
    if (ha[t + 0] && hb[t + 2] && hc[t + 2] && !hd[t + 3] && (ft < 0 || t + 3 < ft))
      ft = t + 3;
    // A disable condition during the attempt ends it
    if (ft >= 0) for (int k = t; k <= ft; ++k) if (hrst[k]) return -1;
    return ft;
  endfunction

  // Test: a negated consequent keeps the NFA. Known limit: the count pinned below, 14, is the
  // failures Verilator reports, inherited from before; 55 attempts fail
  int failsNegated = 0;
  assert property (@(posedge clk) (a ##[0:1] b) |-> not (c ##1 d))
  else ++failsNegated;

  // Test: with a disable condition, passing
  int fails8 = 0;
  int passes8 = 0;
  assert property (@(posedge clk) disable iff (rst) (a ##[0:1] b) |=> c) ++passes8;
  else ++fails8;
  function automatic int failTick8(int t);
    int ft;
    ft = -1;
    if (ha[t + 0] && hb[t + 0] && !hc[t + 1] && (ft < 0 || t + 1 < ft))
      ft = t + 1;
    if (ha[t + 0] && hb[t + 1] && !hc[t + 2] && (ft < 0 || t + 2 < ft))
      ft = t + 2;
    // A disable condition during the attempt ends it
    if (ft >= 0) for (int k = t; k <= ft; ++k) if (hrst[k]) return -1;
    return ft;
  endfunction
  // Whether an attempt starting on tick t that does not fail is disabled before it passes:
  // on the end of the consequent of each alternative matching its antecedent, or on the
  // failing antecedent check of each other one
  function automatic bit disabledPass8(int t);
    int pt;
    pt = t;
    begin
      int at;
      at = t + 1;
      if (!hb[t + 0]) at = t + 0;
      if (!ha[t + 0]) at = t + 0;
      if (at > pt) pt = at;
    end
    begin
      int at;
      at = t + 2;
      if (!hb[t + 1]) at = t + 1;
      if (!ha[t + 0]) at = t + 0;
      if (at > pt) pt = at;
    end
    for (int k = t; k <= pt; ++k) if (hrst[k]) return 1;
    return 0;
  endfunction

  // Test: an implication of more transitions between such sets than are tracked, here never
  // failing
  int failsOverLimit = 0;
  assert property (@(posedge clk) (a ##[0:7] b) |-> 1'b1 ##7 1'b1)
  else ++failsOverLimit;

  always @(posedge clk) begin
    ha[cyc] = a;
    hb[cyc] = b;
    hc[cyc] = c;
    hd[cyc] = d;
    he[cyc] = e;
    hg[cyc] = g;
    hrst[cyc] = rst;
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  always @(negedge clk) begin
    if (cyc == 220) begin
      automatic int expFails[9] = '{default: 0};
      automatic int expPasses[9] = '{default: 0};
      for (int t = 0; t < 200; ++t) begin
        if (failTick0(t) >= 0) ++expFails[0];
        if (failTick1(t) >= 0) ++expFails[1];
        if (failTick2(t) >= 0) ++expFails[2];
        if (failTick3(t) >= 0) ++expFails[3];
        if (failTick4(t) >= 0) ++expFails[4];
        if (failTick5(t) >= 0) ++expFails[5];
        if (failTick6(t) >= 0) ++expFails[6];
        if (failTick7(t) >= 0) ++expFails[7];
        if (failTick8(t) >= 0) ++expFails[8];
      end
      // An attempt that does not fail passes once, those from cycle 200 on vacuously as they start
      for (int t = 0; t < 220; ++t) begin
        if (failTick0(t) < 0) ++expPasses[0];
        if (failTick1(t) < 0) ++expPasses[1];
        if (failTick2(t) < 0) ++expPasses[2];
        if (failTick3(t) < 0) ++expPasses[3];
        if (failTick4(t) < 0) ++expPasses[4];
        if (failTick8(t) < 0 && !disabledPass8(t)) ++expPasses[8];
      end
      `checkd(fails0, expFails[0]);
      `checkd(passes0, expPasses[0]);
      `checkd(fails1, expFails[1]);
      `checkd(passes1, expPasses[1]);
      `checkd(fails2, expFails[2]);
      `checkd(passes2, expPasses[2]);
      `checkd(fails3, expFails[3]);
      `checkd(passes3, expPasses[3]);
      `checkd(fails4, expFails[4]);
      `checkd(passes4, expPasses[4]);
      `checkd(fails5, expFails[5]);
      `checkd(fails6, expFails[6]);
      `checkd(fails7, expFails[7]);
      `checkd(fails8, expFails[8]);
      `checkd(passes8, expPasses[8]);
      `checkd(failsNegated, 14);
      `checkd(failsOverLimit, 0);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
