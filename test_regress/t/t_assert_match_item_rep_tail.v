// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The subroutine calls of a match item after a consecutive repetition range run at each end
// point of the sequence, one for each length (IEEE 1800-2023 16.11), and the matching is the
// same as without the item. The attempts are apart, and the condition of an item holds on at
// most one tick of the threads of an attempt, so that no count depends on how threads ending on
// one tick are counted, nor on whether the threads of an attempt go on after its first match.
// The reference counts the end points from the sampled history of the inputs.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end
  // An attempt every eight ticks at most, and of each, the one tick of its window rg holds on,
  // if any
  wire [2:0] phase = cyc[2:0];
  bit [1:0] selq = 0;
  wire [1:0] sel = phase == 0 ? crc[2:1] : selq;
  always @(posedge clk) if (phase == 0) selq <= crc[2:1];
  wire ra = phase == 0 && (crc[0] || crc[6]);
  wire rf = crc[3] || crc[9];
  wire rg = phase == {1'b0, sel} && (crc[5] || crc[12]);
  // Set between the clock ticks, so the attempts and calls of the ticks 0 to 1000 are counted
  bit done = 0;
  always @(negedge clk) if (cyc > 1000) done <= 1;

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
  `ROW(0, ra |-> rf [*1:2] ##1 (rg, fin(0)), ra |-> rf [*1:2] ##1 rg)
  `ROW(1, ra |-> rf [*1:3] ##0 (rg, fin(1)), ra |-> rf [*1:3] ##0 rg)
  `ROW(2, ra |-> rf [*2:3] ##1 (rg, fin(2)), ra |-> rf [*2:3] ##1 rg)
  // verilator lint_on SIDEEFFECT

  // Reference: the end points of each sequence, its last condition holding
  int ref_calls[3];
  bit [7:0] hra = 0;
  bit [7:0] hrf = 0;
  always @(posedge clk) begin
    automatic bit [7:0] a = {hra[6:0], ra};
    automatic bit [7:0] f = {hrf[6:0], rf};
    if (!done && rg) begin
      if ((a[1] && f[1]) || (a[2] && f[2:1] == 2'b11)) ++ref_calls[0];
      if (f[0] && (a[0] || (a[1] && f[1]) || (a[2] && f[2:1] == 2'b11))) ++ref_calls[1];
      if ((a[2] && f[2:1] == 2'b11) || (a[3] && f[3:1] == 3'b111)) ++ref_calls[2];
    end
    hra = a;
    hrf = f;
  end

  initial begin
    repeat (1012) @(negedge clk);
    for (int k = 0; k < 3; ++k) begin
      `checkd(calls[k], ref_calls[k]);
      `checkd(passes[2 * k], passes[2 * k + 1]);
      `checkd(fails[2 * k], fails[2 * k + 1]);
    end
    // The counts of the reference on this stimulus
    `checkd(ref_calls[0], 27);
    `checkd(ref_calls[1], 19);
    `checkd(ref_calls[2], 34);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
