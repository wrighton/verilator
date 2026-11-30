// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An asserted sequence 'or' of sequences that can each fail, other than of few sequences of
// bounded length ending the property, would meet at a merge vertex that does not report an
// attempt in which every operand fails (IEEE 1800-2023 16.9.7), so it is unsupported

module t (
    input clk
);
  bit [63:0] crc = 64'h5aef_0c8d_d70a_4497;
  wire a = crc[0] | crc[3];
  wire b = crc[5] | crc[9];
  wire c = crc[13] | crc[17];
  wire d = crc[21] | crc[25];

  always @(posedge clk) crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};

  // Operands of several lengths after a ranged delay
  assert property (@(posedge clk)
      c |-> ##[0:2] ((a ##1 b ##1 b) or (a ##1 b ##1 b ##1 b) or (a ##1 b ##1 b ##1 b ##1 b)));
  assert property (@(posedge clk)
      c |=> ##[0:2] ((a ##1 b ##1 b) or (a ##1 b ##1 b ##1 b) or (a ##1 b ##1 b ##1 b ##1 b)));
  // More than four operands
  assert property (@(posedge clk) a |-> (##1 b) or (##2 c) or (##3 a) or (##4 b) or (##5 c));
  // Not at the end of the property
  assert property (@(posedge clk) a |-> ((##1 b) or (##2 c)) ##1 a);
  // Under an intersect, a throughout or a within
  assert property (@(posedge clk) ((a ##1 b) or (b ##1 a)) intersect (c ##1 c));
  assert property (@(posedge clk) ((1'b1 ##1 1'b0) or (1'b1 ##1 1'b0)) intersect (1'b1 ##1 1'b1));
  assert property (@(posedge clk) a |-> c throughout ((##1 b) or (##2 b)));
  assert property (@(posedge clk) ((a ##1 b) or (b ##1 a)) within (c ##3 c));
  assert property (@(posedge clk) a |-> ##[1:2] ((a ##1 b) within (c ##3 c)));
  // Too many alternatives
  assert property (@(posedge clk) (a[*1:9] ##[0:1] c) or (d ##1 c));
  assert property (@(posedge clk) b |-> ((a ##[0:1] c[*1:9]) or (d ##1 c)));
  assert property (@(posedge clk) b |=> ((a[*40:41]) or (d ##1 c)));
  // Operands of unbounded length that can fail
  assert property (@(posedge clk) c |-> ((a ##1 b) or b [* 1:$]) ##1 d);
  assert property (@(posedge clk) c |-> (a ##1 b) or (b ##[1:$] d));
  assert property (@(posedge clk) c |-> (a ##1 b) or (b [-> 1] ##1 d));
  // A repetition of a fixed count
  assert property (@(posedge clk) c |-> (a ##1 b) or (d ##1 b [* 2]));
  // Also where it cannot fail, as an operand matches on a boolean holding on its first tick, or
  // the antecedent rules out the consequent before it
  assert property (@(posedge clk) a ##0 ((a [* 1:2]) or (!c)) ##0 (b || a));
  assert property (@(posedge clk) a |-> ((a [* 1:2]) or (!c)) ##0 (b || a));
  assert property (@(posedge clk) a ##1 !a |-> a ##1 ((b [* 1:$]) or (a)) ##0 (b || c));
  // Long operands
  assert property (@(posedge clk)
      (a ##1 b ##1 c ##1 !a ##1 !b ##1 !c ##1 a ##1 b ##1 c ##1 !a ##1 !b ##1 !c ##1 a ##1 b ##1 c
       ##1 !a ##1 !b ##1 !c) or (b ##1 !a ##1 !c ##1 b ##1 !a ##1 !c ##1 b ##1 !a ##1 !c ##1 b
       ##1 !a ##1 !c ##1 b ##1 !a ##1 !c ##1 b ##1 !a ##1 !c) or (c ##1 !b ##1 !a ##1 c ##1 !b
       ##1 !a ##1 c ##1 !b ##1 !a ##1 c ##1 !b ##1 !a ##1 c ##1 !b ##1 !a ##1 c ##1 !b ##1 !a)
      or (!a ##1 b ##1 !c ##1 !a ##1 b ##1 !c ##1 !a ##1 b ##1 !c ##1 !a ##1 b ##1 !c ##1 !a
       ##1 b ##1 !c ##1 !a ##1 b ##1 !c));
endmodule
