// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A bounded ranged cycle delay in the prefix of a sequence concatenation, also in an operand
// of an 'or' there, is the same as the delay before the rest of the concatenation, which
// concatenation and 'or' of sequences make so (IEEE 1800-2023 16.9.2, 16.9.7). The counts of
// the failures up to cycle 280 are those of a per-attempt reference model over the same
// stimulus, also of an antecedent. The pass statement of a cover also runs on a vacuous
// success (16.14.3), as the pass action of an assertion of its property.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[1], b = crc[3] & crc[4], c = crc[5] ^ crc[7];
  wire [1:0] s1 = crc[14:13], s2 = crc[16:15];
  int count[14];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  // The bounds are constants only once the property is instanced
  property hop(int FIRST = 1, int LAST = 2);
    @(posedge clk) b |-> ((a ##[FIRST:LAST] c) or (!a ##2 !b)) ##1 (a || b);
  endproperty

  // verilog_format: off
  assert property (@(posedge clk) c |-> (##[1:3] a ##1 b [-> 1]))
  else if (cyc <= 280) ++count[0];
  assert property (@(posedge clk) c |-> (c ##[1:2] a) ##1 b [-> 1])
  else if (cyc <= 280) ++count[1];
  assert property (@(posedge clk) c |-> b ##0 ((a ##1 a) or (!c ##[1:2] b)) ##1 (a || c))
  else if (cyc <= 280) ++count[2];
  assert property (hop())
  else if (cyc <= 280) ++count[3];
  assert property (hop(.LAST(4)))
  else if (cyc <= 280) ++count[3];
  // No delay between the parts of what follows the range, on both sides
  assert property (@(posedge clk) a |-> ##[2:4] (c ##0 !b) ##1 (b ##0 (a || c)))
  else if (cyc <= 280) ++count[4];
  assert property (@(posedge clk) c |-> ##[1:2] a ##1 b ##1 c)
  else if (cyc <= 280) ++count[5];
  cover property (@(posedge clk) c |-> (##[1:3] a ##1 b [-> 1]))
    if (cyc <= 280) ++count[6];
  int pass6 = 0;
  assert property (@(posedge clk) c |-> (##[1:3] a ##1 b [-> 1]))
    begin
      if (cyc <= 280) ++pass6;
    end
  else;
  assert property (@(posedge clk) (c ##[1:2] a) ##1 b |-> a)
  else if (cyc <= 280) ++count[7];
  assert property (@(posedge clk) (a ##[1:3] b) ##1 c |=> a)
  else if (cyc <= 280) ++count[8];
  assert property (@(posedge clk) a |-> ##[1:2] b [* 1:2] ##1 a)
  else if (cyc <= 280) ++count[9];
  assert property (@(posedge clk) a |-> (1'b1 ##[1:3] b) ##1 c)
  else if (cyc <= 280) ++count[10];
  assert property (@(posedge clk) a |-> (##[0:1] b) ##1 c)
  else if (cyc <= 280) ++count[11];
  assert property (@(posedge clk) a |-> ##[1:2] (a | b | c) ##1 (a | b | c))
  else if (cyc <= 280) ++count[12];
  assert property (@(posedge clk) a |-> (b [* 1:2] ##[1:2] c) ##1 a)
  else if (cyc <= 280) ++count[13];
  // verilog_format: on

  localparam int EXP[14] = '{12, 17, 117, 28, 161, 111, 267, 13, 20, 126, 120, 155, 13, 170};
  always @(negedge clk) begin
    if (cyc == 300) begin
      for (int i = 0; i < 14; ++i) begin
        if (count[i] != EXP[i]) begin
          $write("%%Error: row %0d got %0d exp %0d\n", i, count[i], EXP[i]);
          $stop;
        end
      end
      if (count[6] != pass6) $stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
