// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A consecutive repetition range of a boolean in the operand of a bounded ranged cycle delay is
// the 'or' of its counts (IEEE 1800-2023 16.9.2, 16.9.7), which is unsupported where it has
// more alternatives than tracked, or in a property counting its passes or negated

module t (
    input clk
);
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[1];
  wire b = crc[3] & crc[4];
  wire c = crc[5] ^ crc[7];
  wire d = crc[9] & crc[11];

  always @(posedge clk) crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};

  assert property (@(posedge clk) c |-> ##[0:2] (a ##1 b [* 2:4]));
  // Two repetitions, and a repetition under an 'or' of another
  assert property (@(posedge clk) c |-> ##[0:1] (a ##1 b [* 1:2] ##1 d [* 1:2]));
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 (b [* 1:2] or (d ##1 c [* 1:2]))));
  // Long repetitions, up to the counts lowered
  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [* 63:64]));
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 b [* 49:64] ##1 d [* 49:64]));
  // Counting passes or negated, which the 'or' would miscount, over 300 cycles with a pass
  // action (before: 136 failures and 216 passes, where 94 attempts fail and 206 pass), a cover
  // (before: 72 hits, where 115 attempts match; under an 'or', 118 where 186 match) or a
  // negation (before: 67 failures, where 57 attempts fail)
  int passes = 0;
  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [* 1:2])) passes++;
  cover property (@(posedge clk) ##[1:3] (a ##1 b [* 1:2]));
  cover property (@(posedge clk) ##[1:3] ((a ##1 b [* 1:2]) or (d ##1 a)));
  assert property (@(posedge clk) c |-> not (##[1:3] (a ##1 b [* 1:2])));
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 (b [* 2] or d))) passes++;
endmodule
