// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// After $asserton, an attempt starts on the next tick (IEEE 1800-2023 20.11), also of a property
// whose operands are constant: attempts of ticks 9 to 15 pass by tick 16, of an implication of
// an antecedent of two matches, whose last decides, 9 to 14
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  wire [1:0] ph = cyc[1:0];
  wire k = ph <= 3;  // Constant true
  wire s = cyc >= 0;  // True, not constant

  int np[6];
  assert property (@(posedge clk) k ##[1:2] k) ++np[0];
  assert property (@(posedge clk) k ##1 k) ++np[1];
  assert property (@(posedge clk) (k ##[1:2] k) |-> k) ++np[2];
  assert property (@(posedge clk) s ##[1:2] s) ++np[3];
  assert property (@(posedge clk) s ##1 s) ++np[4];
  assert property (@(posedge clk) (s ##[1:2] s) |-> s) ++np[5];

  initial $assertoff;
  always @(negedge clk) begin
    if (cyc == 8) $asserton;
    if (cyc == 16) begin
      for (int i = 0; i < 6; ++i) `checkd(np[i], i % 3 == 2 ? 6 : 7);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
