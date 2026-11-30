// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The pass statement of a cover property runs on each success, the vacuous ones included
// (IEEE 1800-2023 16.14.3). Of a |-> (b |=> s.triggered), an attempt succeeds vacuously on its
// start tick where a does not hold, or where a does and b does not, so the implication in the
// consequent succeeds vacuously (16.12.7, 16.14.8), and nonvacuously on the next tick where
// sequence s ends there (16.13.6). Checked per tick against a model of the attempts.
module t (
    input clk
);
  int cyc = 0;
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[1];
  wire b = crc[4] ^ crc[6];
  wire c = crc[8] | crc[9];
  wire d = crc[12] | crc[14];

  sequence s_cd;
    @(posedge clk) c ##1 d;
  endsequence

  int passes = 0;
  cover property (@(posedge clk) a |-> (b |=> s_cd.triggered)) passes++;

  // Of the model, reading the values sampled on the tick
  int exp_passes = 0;
  int vacuous_a = 0, vacuous_b = 0, nonvacuous = 0;
  bit a1 = 0, b1 = 0, c1 = 0;
  always @(posedge clk) begin
    vacuous_a += int'(!a);
    vacuous_b += int'(a && !b);
    nonvacuous += int'(a1 && b1 && c1 && d);
    exp_passes += int'(!a) + int'(a && !b) + int'(a1 && b1 && c1 && d);
    a1 <= a;
    b1 <= b;
    c1 <= c;
  end

  int bad_ticks = 0;
  always @(negedge clk) begin
    if (passes != exp_passes) ++bad_ticks;
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 99) begin
      `checkd(bad_ticks, 0);
      // Each kind of success occurred
      if (vacuous_a == 0 || vacuous_b == 0 || nonvacuous == 0) `stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
