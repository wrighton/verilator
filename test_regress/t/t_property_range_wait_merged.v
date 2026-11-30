// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A property counting only its failures, with a bounded ranged cycle delay before a sequence
// ending in a wait that cannot fail, fails as without the wait (IEEE 1800-2023 16.9.2), which
// the NFA lowers by the candidates of the range, not per attempt. The counts of the failures up
// to cycle 280 are those of a per-attempt reference model over the same stimulus; the
// statistics count the properties still lowered per attempt.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[1], b = crc[3] & crc[4];
  wire c = crc[5] ^ crc[7], d = crc[9] & crc[11] & crc[13];
  int count[8];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  // verilog_format: off
  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [-> 1]))
  else if (cyc <= 280) ++count[0];
  assert property (@(posedge clk) c |=> ##[1:3] (a ##1 b [-> 1:2]))
  else if (cyc <= 280) ++count[1];
  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [= 1]))
  else if (cyc <= 280) ++count[2];
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 b [* 1:$]))
  else if (cyc <= 280) ++count[3];
  assert property (@(posedge clk) c |-> ##[1:2] (a ##[1:$] b))
  else if (cyc <= 280) ++count[4];
  assert property (@(posedge clk) ##[1:3] (a ##1 d [-> 1]))
  else if (cyc <= 280) ++count[5];
  // Per attempt: an operand of the range of variable length, and a throughout
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 (b ##[1:2] (a ##1 d [-> 1]))))
  else if (cyc <= 280) ++count[6];
  assert property (@(posedge clk) c |-> ##[1:3] (a throughout b [-> 1]))
  else if (cyc <= 280) ++count[7];
  // verilog_format: on

  localparam int EXP[8] = '{12, 12, 12, 97, 17, 20, 101, 51};
  always @(negedge clk) begin
    if (cyc == 300) begin
      for (int i = 0; i < 8; ++i) begin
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
