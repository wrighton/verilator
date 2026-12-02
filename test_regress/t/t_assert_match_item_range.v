// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The subroutine calls of a match item after a ranged delay run at each end point of its step
// (IEEE 1800-2023 16.11), and the matching is the same as without the item. The attempts are
// apart, and the condition of an item holds on at most one tick of the threads of an attempt, so
// that no count depends on how threads ending on one tick are counted (without a local variable,
// the item is evaluated once for them, the merged-attempt model of the SIDEEFFECT warning), nor
// on whether the threads of an attempt go on after its first match, but of row 8, of a constant
// condition, whose items run at each end point, also after the attempt passes. The reference
// counts the ticks of a thread at the step from the sampled history of the inputs.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  // An attempt every eight ticks at most, and of each, the one tick of its window rb and rc hold
  // on, if any
  wire [2:0] phase = cyc[2:0];
  bit [1:0] selbq = 0;
  bit [1:0] selcq = 0;
  wire [1:0] selb = phase == 0 ? crc[2:1] : selbq;
  wire [1:0] selc = phase == 0 ? crc[4:3] : selcq;
  always @(posedge clk) begin
    if (phase == 0) begin
      selbq <= crc[2:1];
      selcq <= crc[4:3];
    end
  end
  wire ra = phase == 0 && (crc[0] || crc[6]);
  wire rb = phase == {1'b0, selb} && crc[5];
  wire rc = phase == {1'b0, selc} + 3'd1 && (crc[11] || crc[12]);
  // Disables the attempt of its window, if any, on its third tick
  wire dis = phase == 2 && crc[13];
  wire rx = crc[7] || crc[10];
  // Set between the clock ticks, so the attempts and calls of the ticks 0 to 1000 are counted
  bit done = 0;
  always @(negedge clk) if (cyc > 1000) done <= 1;

  // verilator lint_off SIDEEFFECT
  int calls[11];
  int passes[22], fails[22];  // Of the rows other than 5
  function automatic void fin(int k);
    ++calls[k];
  endfunction
  // Each row with the item and without it
`define ROW(k, dis, withItem, withoutItem) \
  assert property (@(posedge clk) disable iff (dis) withItem) ++passes[2 * k]; \
  else ++fails[2 * k]; \
  assert property (@(posedge clk) disable iff (dis) withoutItem) ++passes[2 * k + 1]; \
  else ++fails[2 * k + 1];
  `ROW(0, done, ra ##[0:1] (rb, fin(0)), ra ##[0:1] rb)
  `ROW(1, done, ra |-> ##[1:3] (rb, fin(1)), ra |-> ##[1:3] rb)
  `ROW(2, done, ra |=> rc ##[0:2] (rb, fin(2)), ra |=> rc ##[0:2] rb)
  `ROW(3, done, (ra, fin(3)) ##[1:2] rb, ra ##[1:2] rb)
  `ROW(4, done, ra |-> (rb ##[1:2] (rc, fin(4))), ra |-> (rb ##[1:2] rc))
  // The item at the vertices of the antecedent's ranged delay, run once a thread, the passes of
  // which are those of the merged automaton the item takes it to, not of the attempts
  assert property (@(posedge clk) disable iff (done) (ra ##[0:1] (rb, fin(5))) |-> rc) else;
  // A disable ends the threads of the ranged delay
  `ROW(6, done || dis, ra |-> ##[1:3] (rb, fin(6)), ra |-> ##[1:3] rb)
  // The items of two operands of an 'or', which its automaton enters on one tick
  `ROW(7, done, (ra ##1 (rb, fin(7))) or (ra ##2 (rb, fin(7))), (ra ##1 rb) or (ra ##2 rb))
  // The item the whole condition of the step, of a constant boolean
  `ROW(8, done, ra |-> ##[1:2] (1'b1, fin(8)), ra |-> ##[1:2] 1'b1)
  // A throughout ends them on a tick its condition fails
  `ROW(9, done, ra |-> (rx throughout ##[1:3] (rb, fin(9))), ra |-> (rx throughout ##[1:3] rb))
  // After the ring of the fixed delay of a lower bound of two ticks
  `ROW(10, done, ra |-> ##[2:3] (rb, fin(10)), ra |-> ##[2:3] rb)
  // verilator lint_on SIDEEFFECT

  // One attempt, whose item runs on each tick of the range
  int one[3];
  function automatic void fone(int k);
    ++one[k];
  endfunction
  // verilator lint_off SIDEEFFECT
  assert property (@(posedge clk) cyc == 1 |-> ##[2:3] (1'b1, fone(0)));
  assert property (@(posedge clk) cyc == 1 |-> ##[2:4] (1'b1, fone(1)));
  assert property (@(posedge clk) cyc == 1 |-> ##[3:5] (1'b1, fone(2)));
  // verilator lint_on SIDEEFFECT

  // Reference: the ticks of a thread at the step of each item, its condition holding
  int ref_calls[11];
  bit [7:0] hra = 0;
  bit [7:0] hrb = 0;
  bit [7:0] hrc = 0;
  bit [7:0] hdis = 0;
  bit [7:0] hrx = 0;
  always @(posedge clk) begin
    automatic bit [7:0] a = {hra[6:0], ra};
    automatic bit [7:0] b = {hrb[6:0], rb};
    automatic bit [7:0] c = {hrc[6:0], rc};
    automatic bit [7:0] d = {hdis[6:0], dis};
    automatic bit [7:0] x = {hrx[6:0], rx};
    if (!done) begin
      if (rb && (a[0] || a[1])) ++ref_calls[0];
      if (rb && (a[1] || a[2] || a[3])) ++ref_calls[1];
      if (rb && ((a[1] && c[0]) || (a[2] && c[1]) || (a[3] && c[2]))) ++ref_calls[2];
      if (ra) ++ref_calls[3];
      if (rc && ((a[1] && b[1]) || (a[2] && b[2]))) ++ref_calls[4];
      if (rb && (a[0] || a[1])) ++ref_calls[5];
      if (rb && ((a[1] && d[1:0] == 0) || (a[2] && d[2:0] == 0) || (a[3] && d[3:0] == 0))) begin
        ++ref_calls[6];
      end
      if (rb && (a[1] || a[2])) ++ref_calls[7];
      if (a[1] || a[2]) ++ref_calls[8];
      if (rb && ((a[1] && x[1:0] == 2'b11) || (a[2] && x[2:0] == 3'b111)
                 || (a[3] && x[3:0] == 4'b1111))) begin
        ++ref_calls[9];
      end
      if (rb && (a[2] || a[3])) ++ref_calls[10];
    end
    hra = a;
    hrb = b;
    hrc = c;
    hdis = d;
    hrx = x;
  end

  initial begin
    repeat (1012) @(negedge clk);
    for (int k = 0; k < 11; ++k) begin
      `checkd(calls[k], ref_calls[k]);
      `checkd(passes[2 * k], passes[2 * k + 1]);
      `checkd(fails[2 * k], fails[2 * k + 1]);
    end
    // The counts of the reference on this stimulus
    `checkd(ref_calls[0], 24);
    `checkd(ref_calls[1], 54);
    `checkd(ref_calls[2], 4);
    `checkd(ref_calls[3], 91);
    `checkd(ref_calls[4], 2);
    `checkd(ref_calls[5], 24);
    `checkd(ref_calls[6], 36);
    `checkd(ref_calls[7], 25);
    `checkd(ref_calls[8], 180);
    `checkd(ref_calls[9], 26);
    `checkd(ref_calls[10], 38);
    `checkd(one[0], 2);
    `checkd(one[1], 3);
    `checkd(one[2], 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
