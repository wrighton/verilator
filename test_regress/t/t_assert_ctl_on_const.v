// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An attempt starts on each tick while assertions are on (IEEE 1800-2023 20.11), also of a
// property whose operands are constant: after $asserton between ticks, the attempt of the next
// tick starts. After a control task in the time step of a tick, the attempt of that tick follows
// it, the control being as when the attempt starts (16.12). A control of only some directives
// leaves the others. Assertions are on at ticks 3 to 7 and 12 to 24, covers at ticks 3 to 7 and
// 12 to 27; an implication, of an antecedent of two matches whose last decides, resolves a tick
// after the others.
module t;
  logic clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;
  wire [1:0] ph = cyc[1:0];
  wire k = ph <= 3;  // Constant true
  wire s = cyc >= 0;  // True, not constant

  int np[6], nc[2];
  assert property (@(posedge clk) k ##[1:2] k) ++np[0];
  assert property (@(posedge clk) k ##1 k) ++np[1];
  assert property (@(posedge clk) (k ##[1:2] k) |-> k) ++np[2];
  assert property (@(posedge clk) s ##[1:2] s) ++np[3];
  assert property (@(posedge clk) s ##1 s) ++np[4];
  assert property (@(posedge clk) (s ##[1:2] s) |-> s) ++np[5];
  cover property (@(posedge clk) k ##1 k) ++nc[0];
  cover property (@(posedge clk) k ##[1:2] k) ++nc[1];

  // Between ticks
  localparam realtime BETWEEN_2_3 = 32;
  localparam realtime BETWEEN_24_25 = 220;
  initial begin
    $assertoff;
    #BETWEEN_2_3 $asserton;
    // Off for assertions, not covers
    #BETWEEN_24_25 $assertcontrol(4, 1, 1);
  end
  // In the time step of a tick
  always @(posedge clk) begin
    if (cyc == 8) $assertoff;
    if (cyc == 12) $asserton;
  end
  always @(negedge clk) begin
    if (cyc == 6) begin
      // The attempts of ticks 3 and 4
      `checkd(np[0], 2);
      `checkd(np[1], 2);
      `checkd(np[2], 1);
      `checkd(np[3], 2);
      `checkd(np[4], 2);
      `checkd(np[5], 1);
      `checkd(nc[0], 2);
      `checkd(nc[1], 2);
    end
    // Of a sequence of fixed length, not of the attempts of tick 8, but of tick 12
    if (cyc == 10) begin
      `checkd(np[1], 5);
      `checkd(np[4], 5);
      `checkd(nc[0], 5);
    end
    if (cyc == 14) begin
      `checkd(np[1], 6);
      `checkd(np[4], 6);
      `checkd(nc[0], 6);
    end
    if (cyc == 28) begin
      for (int i = 0; i < 6; ++i) `checkd(np[i], 18);
      // The attempt of tick 27 is pending
      for (int i = 0; i < 2; ++i) `checkd(nc[i], 20);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
