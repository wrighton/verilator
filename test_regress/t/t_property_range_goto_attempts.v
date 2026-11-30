// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A bounded ranged cycle delay before an element without a length bound, a goto or
// nonconsecutive repetition, also under 'throughout', a repetition or a delay without a
// maximum, fails each attempt once, when no candidate of its window can still match (IEEE
// 1800-2023 16.9.2, 16.9.9). The counts of the failures and of the passes up to cycle 280 are
// those of a per-attempt reference model over the same stimulus. The pass statement of a cover
// also runs on a vacuous success (16.14.3), as the pass action of an assertion of its property.

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[1], b = crc[3] & crc[4];
  wire c = crc[5] ^ crc[7], d = crc[9] & crc[11] & crc[13];
  int count[20];
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
  end

  // verilog_format: off
  assert property (@(posedge clk) ##[1:3] (a ##1 b [-> 1]))
  else if (cyc <= 280) ++count[0];
  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [-> 1]))
  else if (cyc <= 280) ++count[1];
  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [-> 1:2]))
  else if (cyc <= 280) ++count[2];
  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [= 1]))
  else if (cyc <= 280) ++count[3];
  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [-> 2]))
  else if (cyc <= 280) ++count[4];
  assert property (@(posedge clk) c |-> ##[1:3] (a throughout b [-> 1]))
  else if (cyc <= 280) ++count[5];
  assert property (@(posedge clk) c |-> ##[0:5] ((a == 1'b0) throughout ($fell(d) [-> 1])))
  else if (cyc <= 280) ++count[6];
  assert property (@(posedge clk) $rose(c) |-> ##[1:3] ((b == 0) throughout (!c [-> 1])))
  else if (cyc <= 280) ++count[7];
  assert property (@(posedge clk) c |=> ##[1:3] (a ##1 b [-> 1]))
  else if (cyc <= 280) ++count[8];
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 (b ##[1:2] (a ##1 c [-> 1]))))
  else if (cyc <= 280) ++count[9];
  assert property (@(posedge clk) c |-> ##[1:3] (1'b1 ##1 b [-> 1]))
  else if (cyc <= 280) ++count[10];
  assert property (@(posedge clk) c |-> ##[1:3] (1'b1 throughout b [-> 1]))
  else if (cyc <= 280) ++count[11];
  assert property (@(posedge clk) disable iff (d) c |-> ##[1:3] (a ##1 b [-> 1]))
  else if (cyc <= 280) ++count[12];
  cover property (@(posedge clk) c |-> ##[1:3] (a ##1 b [-> 1]))
    if (cyc <= 280) ++count[13];
  assert property (@(posedge clk) c |-> ##[1:3] (a throughout b [-> 1]))
    begin
      if (cyc <= 280) ++count[14];
    end
  else;
  assert property (@(posedge clk) c |-> ##[1:2] ((a throughout b [* 0:1]) ##1 d ##1 b [-> 1]))
  else if (cyc <= 280) ++count[15];
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 b [* 1:$]))
  else if (cyc <= 280) ++count[16];
  assert property (@(posedge clk) c |-> ##[1:2] (a ##[1:$] b))
  else if (cyc <= 280) ++count[17];
  assert property (@(posedge clk) c |-> ##[1:2] (a ##1 b [-> 1] ##1 a))
  else if (cyc <= 280) ++count[18];
  cover property (@(posedge clk) c |-> ##[1:2] (a ##[1:$] b))
    if (cyc <= 280) ++count[19];
  int pass13 = 0, pass19 = 0;
  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [-> 1]))
    begin
      if (cyc <= 280) ++pass13;
    end
  else;
  assert property (@(posedge clk) c |-> ##[1:2] (a ##[1:$] b))
    begin
      if (cyc <= 280) ++pass19;
    end
  else;
  // A goto repetition in the prefix of a nested element before a wait without bound fails as
  // when not nested
  int nested_fails = 0, flat_fails = 0;
  assert property (@(posedge clk) c |-> ((b [-> 2] ##1 a) ##1 d) ##[1:$] a)
  else if (cyc <= 280) ++nested_fails;
  assert property (@(posedge clk) c |-> (b [-> 2] ##1 a ##1 d) ##[1:$] a)
  else if (cyc <= 280) ++flat_fails;
  // verilog_format: on

  localparam int EXP[20] = '{
      20, 12, 12, 12, 12, 51, 120, 13, 12, 101, 0, 0, 4, 267, 228, 107, 97, 17, 40, 262
  };
  always @(negedge clk) begin
    if (cyc == 300) begin
      for (int i = 0; i < 20; ++i) begin
        if (count[i] != EXP[i]) begin
          $write("%%Error: row %0d got %0d exp %0d\n", i, count[i], EXP[i]);
          $stop;
        end
      end
      if (count[13] != pass13 || count[19] != pass19) $stop;
      if (nested_fails == 0 || nested_fails != flat_fails) begin
        $write("%%Error: nested %0d flat %0d\n", nested_fails, flat_fails);
        $stop;
      end
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
