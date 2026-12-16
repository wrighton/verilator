// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A negation fails once for each attempt its operand matches, also several attempts matching on
// one tick in the range of a long delay, and once for an attempt matching several times
// (IEEE 1800-2023 16.12.3)
module t;
  logic clk = 0;
  always #5 clk = ~clk;

  // Three attempts of a, one match of b in range of all of them
  logic a = 0, b = 0;
  int fails_long = 0, fails_short = 0, fails_open = 0;
  assert property (@(posedge clk) not (a ##[1:300] b))
  else ++fails_long;
  assert property (@(posedge clk) not (a ##[1:9] b))
  else ++fails_short;
  assert property (@(posedge clk) not (a ##[1:$] b))
  else ++fails_open;

  // One attempt of c, two matches of d
  logic c = 0, d = 0;
  int fails_once_long = 0, fails_once_open = 0;
  assert property (@(posedge clk) not (c ##[1:300] d))
  else ++fails_once_long;
  assert property (@(posedge clk) not (c ##[3:$] d))
  else ++fails_once_open;

  // Fixed-length negations, each of whose attempts match on a tick of their own
  logic e = 0, f = 0;
  int fails_fixed[16];
  for (genvar i = 0; i < 16; ++i) begin : g_fixed
    assert property (@(posedge clk) not (e ##1 f))
    else ++fails_fixed[i];
  end

  // A bounded always, each of whose attempts holds a fixed number of ticks after its start
  int fails_always = 0;
  assert property (@(posedge clk) not (always [1:3] a))
  else ++fails_always;

  initial begin
    @(negedge clk);
    a = 1;
    e = 1;
    c = 1;
    @(negedge clk);
    c = 0;
    f = 1;
    @(negedge clk);
    e = 0;
    f = 0;
    @(negedge clk);
    a = 0;
    repeat (4) @(negedge clk);
    b = 1;
    d = 1;
    @(negedge clk);
    b = 0;
    d = 0;
    `checkd(fails_once_long, 1);
    `checkd(fails_once_open, 1);
    @(negedge clk);
    d = 1;
    @(negedge clk);
    d = 0;
    `checkd(fails_once_long, 1);
    `checkd(fails_once_open, 1);
    repeat (5) @(negedge clk);
    `checkd(fails_long, 3);
    `checkd(fails_short, 3);
    `checkd(fails_open, 3);
    `checkd(fails_once_long, 1);
    `checkd(fails_once_open, 1);
    // e on ticks 1 and 2, f on tick 2: the attempt of tick 1 matches
    for (int i = 0; i < 16; ++i) `checkd(fails_fixed[i], 1);
    // a on ticks 1 to 3: the attempt of tick 0 holds
    `checkd(fails_always, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
