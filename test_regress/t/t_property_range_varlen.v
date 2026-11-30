// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A bounded ranged cycle delay before a sequence with a repetition of a fixed count, which is a
// concatenation (IEEE 1800-2023 16.9.2), and as controls before a ranged cycle delay and an 'or'.
// The counts of the failures up to cycle 280 are those of a per-attempt reference model over the
// same stimulus, also with a pass action.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[1], b = crc[3] & crc[4], c = crc[5] ^ crc[7];
  int count[6];
  int passes = 0;
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  // verilog_format: off
  assert property (@(posedge clk) c |-> ##[1:2] (a ##[1:2] b))
  else if (cyc <= 280) ++count[0];
  assert property (@(posedge clk) c |-> ##[1:3] (a ##[1:2] b ##1 c))
  else if (cyc <= 280) ++count[1];
  assert property (@(posedge clk) c |-> ##[1:2] ((a ##1 b) or c))
  else if (cyc <= 280) ++count[2];
  assert property (@(posedge clk) c |-> ##[1:3] b [* 2])
  else if (cyc <= 280) ++count[3];
  assert property (@(posedge clk) c |-> ##[0:2] (a ##1 b [* 3]))
  else if (cyc <= 280) ++count[4];
  assert property (@(posedge clk) c |-> ##[1:3] b [* 2]) ++passes;
  else if (cyc <= 280) ++count[5];
  // verilog_format: on

  localparam int EXP[6] = '{78, 80, 26, 96, 116, 96};
  always @(negedge clk) begin
    if (cyc == 300) begin
      for (int i = 0; i < 6; ++i) begin
        if (count[i] != EXP[i]) begin
          $write("%%Error: row %0d got %0d exp %0d\n", i, count[i], EXP[i]);
          $stop;
        end
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
