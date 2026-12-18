// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An $assertkill a process of a clock edge calls, before the evaluations of the concurrent
// assertions, as a reset or an immediate assertion's action, or, by a define, a deferred one's,
// or a procedural concurrent assertion's action, ends the attempts executing then (IEEE
// 1800-2023 20.11), in a design whose actions of concurrent assertions may kill

module t;
  logic clk = 0;
  int n = 0;
  bit rst = 0;
  int fails = 0;

  // An action that may kill, never failing
  assert property (@(posedge clk) n != 99)
  else $assertkill;

  // A reset on the tick of n == 2
  always @(posedge clk)
    if (rst) begin
      $assertkill;
      $asserton;
    end
  // An immediate assertion's action on the tick of n == 4
  always @(posedge clk) begin
    assert (n != 4)
    else begin
      $assertkill;
      $asserton;
    end
  end
`ifdef DEFERRED
  // A deferred one's on the tick of n == 6
  always @(posedge clk) begin
    assert final (n != 6)
    else begin
      $assertkill;
      $asserton;
    end
  end
`endif
`ifdef PROCEDURAL
  // A procedural concurrent assertion's on the tick of n == 8
  always @(posedge clk) begin
    assert property (n != 8)
    else begin
      $assertkill;
      $asserton;
    end
  end
`endif

  // The attempt of the tick before each kill decides on the tick after it, unless the kill ends
  // it, or, for the procedural concurrent assertion, whose action runs with the evaluations,
  // also the attempt of its tick
  assert property (@(posedge clk) (n == 1 || n == 3) |=> ##1 1'b0)
  else ++fails;
`ifdef DEFERRED
  assert property (@(posedge clk) n == 5 |=> ##1 1'b0)
  else ++fails;
  // Starting on the tick of the deferred action, which runs in the Postponed region after
  // its evaluation (IEEE 1800-2023 16.4), so ended
  assert property (@(posedge clk) n == 6 |=> 1'b0)
  else ++fails;
`endif
`ifdef PROCEDURAL
  assert property (@(posedge clk) n == 7 |=> ##1 1'b0)
  else ++fails;
  assert property (@(posedge clk) n == 8 |=> 1'b0)
  else ++fails;
`endif

  initial begin
    $assertvacuousoff;
    for (n = 1; n <= 10; ++n) begin
      rst = n == 2;
      #5 clk = 1;
      #5 clk = 0;
    end
    `checkd(fails, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
