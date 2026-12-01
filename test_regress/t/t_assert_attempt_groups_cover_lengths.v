// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A cover of an implication whose consequent has matches of several lengths, as of a repetition
// range, also of an empty match, counts an attempt once, at its first match (IEEE 1800-2023
// 16.14.3), and runs its pass statement for it, and for a vacuous success, as the pass action of
// an assertion of it runs. The counts are those of a per-attempt reference. Without
// --coverage-user, the pass statements run as with it.

module t (
    input clk
);
  localparam int N = 7;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8dd70a4497;
  wire live = cyc < 190;
  wire a = (crc[0] | crc[3]) && live;
  wire b = (crc[5] | crc[9]) && live;
  wire c = (crc[13] | crc[17]) && live;
  wire d = (crc[21] | crc[25]) && live;
  int runs[N];
  int seqRuns = 0;
  cover property (@(posedge clk) c |-> a ##1 b [*0:1]) ++runs[0];
  cover property (@(posedge clk) c |-> b ##1 a [*0:1]) ++runs[1];
  cover property (@(posedge clk) c |=> a ##1 b [*0:1]) ++runs[2];
  cover property (@(posedge clk) c |-> a ##1 b [*1:2]) ++runs[3];
  cover property (@(posedge clk) c |-> a ##1 b [*0:3]) ++runs[4];
  cover property (@(posedge clk) c |-> a ##0 (b [*0:1] ##1 d)) ++runs[5];
  cover property (@(posedge clk) b ##1 a [*0:1]) ++runs[6];
  // Assertions of the implications, whose pass actions run as the pass statements
  int passes[N - 1];
  assert property (@(posedge clk) c |-> a ##1 b [*0:1]) ++passes[0];
  else;
  assert property (@(posedge clk) c |-> b ##1 a [*0:1]) ++passes[1];
  else;
  assert property (@(posedge clk) c |=> a ##1 b [*0:1]) ++passes[2];
  else;
  assert property (@(posedge clk) c |-> a ##1 b [*1:2]) ++passes[3];
  else;
  assert property (@(posedge clk) c |-> a ##1 b [*0:3]) ++passes[4];
  else;
  assert property (@(posedge clk) c |-> a ##0 (b [*0:1] ##1 d)) ++passes[5];
  else;
  // A cover sequence counts every match
  cover sequence (@(posedge clk) b ##1 a [*0:1]) ++seqRuns;

  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 210) begin
      for (int k = 0; k < N - 1; ++k) `checkd(runs[k], passes[k]);
      `checkd(runs[0], 171);
      `checkd(runs[1], 167);
      `checkd(runs[2], 171);
      `checkd(runs[3], 138);
      `checkd(runs[4], 171);
      `checkd(runs[5], 154);
      `checkd(runs[6], 135);
      `checkd(seqRuns, 231);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
