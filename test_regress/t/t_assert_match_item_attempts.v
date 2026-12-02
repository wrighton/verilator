// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A subroutine call of a match item does not change the matching (IEEE 1800-2023 16.11): the
// pass and fail actions of a property with one run once for each attempt passing or failing,
// as of the property without it (16.14.1), also where the attempts overlap. The calls run at
// each end point of their subsequence, also of a cover property: of one attempt below, once.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  wire ra = crc[0] | crc[3];
  wire rb = crc[5] | crc[8];
  wire rc = crc[11];
  // Set between the clock ticks, so the attempts of the ticks 0 to 200 are counted
  bit done = 0;
  always @(negedge clk) if (cyc > 200) done <= 1;

  // verilator lint_off SIDEEFFECT
  int calls[3];
  int passes[6], fails[6];
  function automatic void fin(int k);
    ++calls[k];
  endfunction
  // Each row with the item and without it
`define ROW(k, withItem, withoutItem) \
  assert property (@(posedge clk) disable iff (done) withItem) ++passes[2 * k]; \
  else ++fails[2 * k]; \
  assert property (@(posedge clk) disable iff (done) withoutItem) ++passes[2 * k + 1]; \
  else ++fails[2 * k + 1];
  `ROW(0, ra ##[1:2] (rb, fin(0)) ##1 rc, ra ##[1:2] rb ##1 rc)
  `ROW(1, (ra ##[0:1] (rb, fin(1))) |-> rc, (ra ##[0:1] rb) |-> rc)
  `ROW(2, ra |-> rb ##[1:2] (rc, fin(2)) ##1 rb, ra |-> rb ##[1:2] rc ##1 rb)
  // One attempt each, of a2 on tick 2, of s2 for the repetition of a23 on ticks 2 and 3
  wire a2 = cyc == 2;
  wire s2 = cyc == 2;
  wire a23 = cyc == 2 || cyc == 3;
  wire b3 = cyc == 3;
  wire b34 = cyc == 3 || cyc == 4;
  wire c4 = cyc == 4;
  wire c5 = cyc == 5;
  int once[10];
  int onceHits = 0;
  function automatic void fonce(int k);
    ++once[k];
  endfunction
  cover property (@(posedge clk) a2 [*1:2] ##1 (b3, fonce(0)));
  cover property (@(posedge clk) a2 [*1:2] ##1 (b3, fonce(1))) ++onceHits;
  cover property (@(posedge clk) a2 |-> a2 [*1:2] ##1 (1'b1, fonce(2)));
  cover property (@(posedge clk) s2 ##0 a23 [*1:3] ##0 (b3, fonce(3)));
  cover property (@(posedge clk) s2 ##0 a23 [*2:3] ##1 (c4, fonce(4)));
  cover property (@(posedge clk) a2 ##1 b34 [*1:3] ##1 (c5, fonce(5)));
  cover property (@(posedge clk) a2 ##1 b34 [*1:2] ##0 (b34 && c4, fonce(6)));
  cover property (@(posedge clk) a2 |-> a23 [*1:2] ##1 (c4, fonce(7)));
  cover property (@(posedge clk) a2 |=> b34 [*2:3] ##0 (c4, fonce(8)));
  assert property (@(posedge clk) a2 |-> a2 [*1:2] ##1 (b3, fonce(9)))
  else;
  // Of overlapping attempts, each item once a tick a thread is at it: of the operands of an
  // 'or', ending on one tick for attempts of different ticks, each its own
  int dense[4];
  function automatic void fdense(int k);
    ++dense[k];
  endfunction
  cover property (@(posedge clk) disable iff (done)
                  (ra ##1 (rb, fdense(0))) or (ra ##2 (rb, fdense(0))));
  cover property (@(posedge clk) disable iff (done)
                  (ra ##1 (rb, fdense(1))) or (ra ##2 (rb, fdense(2))));
  cover property (@(posedge clk) disable iff (done) ra [*1:2] ##1 (rb, fdense(3)));
  // verilator lint_on SIDEEFFECT

  // Reference: the ticks a thread is at each item, rb holding
  int refDense[4];
  bit [1:0] hra = 0;
  always @(posedge clk) begin
    if (!done && rb) begin
      refDense[0] += int'(hra[0]) + int'(hra[1]);
      refDense[1] += int'(hra[0]);
      refDense[2] += int'(hra[1]);
      refDense[3] += int'(hra[0]);
    end
    hra = {hra[0], ra};
  end

  initial begin
    repeat (212) @(negedge clk);
    for (int k = 0; k < 3; ++k) begin
      `checkd(passes[2 * k], passes[2 * k + 1]);
      `checkd(fails[2 * k], fails[2 * k + 1]);
    end
    for (int k = 0; k < 10; ++k) `checkd(once[k], 1);
    for (int k = 0; k < 4; ++k) `checkd(dense[k], refDense[k]);
    `checkd(onceHits, 1);
    // The counts of the attempts on this stimulus
    `checkd(passes[1], 85);
    `checkd(passes[3], 113);
    `checkd(passes[5], 126);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
