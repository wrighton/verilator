// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  // Instances of a hierarchical block with delays, at their times in the parent
  bit clk = 0;
  bit clk2 = 0;
  int d1 = 0;
  int d2 = 0;
  int q1, q2, ticks1, ticks2, late1, late2;
  // And of one without inputs
  int ticks3, late3;
  gen u3 (
      .ticks(ticks3),
      .late(late3)
  );
  sub u1 (
      .clk(clk),
      .d(d1),
      .q(q1),
      .ticks(ticks1),
      .late(late1)
  );
  sub u2 (
      .clk(clk2),
      .d(d2),
      .q(q2),
      .ticks(ticks2),
      .late(late2)
  );

  initial begin
    d1 = 5;
    d2 = 6;
    #1;
    `checkd(ticks1, 0);
    `checkd(late1, 0);
    #3;  // 4
    `checkd(ticks1, 1);
    `checkd(ticks2, 1);
    `checkd(ticks3, 1);
    #3.1;  // 7.1
    `checkd(late1, 7);
    `checkd(late3, 7);
    #0.2;  // 7.3
    `checkd(late1, 8);
    `checkd(late2, 8);
    `checkd(late3, 8);
    #2.7;  // 10, after the first rising edge at 9
    `checkd(ticks1, 2);
    clk = 1;
    #0.5;  // 10.5, the register's update is 1 later
    `checkd(q1, 0);
    d1 = 9;
    #1;  // 11.5
    `checkd(q1, 5);
    `checkd(q2, 0);
    clk = 0;
    clk2 = 1;  // 11.5, the edge of the second instance
    #0.9;  // 12.4
    `checkd(q2, 0);
    #0.2;  // 12.6
    `checkd(q2, 6);
    #7.4;  // 20
    clk = 1;
    #0.999;  // 20.999
    `checkd(q1, 5);
    #0.002;  // 21.001
    `checkd(q1, 9);
    `checkd(ticks1, 4);
    `checkd(ticks3, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule

module sub (
    input bit clk,
    input int d,
    output int q,
    output int ticks,
    output int late
);
  /*verilator hier_block*/
  // A register of a delayed nonblocking assignment
  always @(posedge clk) q <= #1 d;
  // A clock of its own, rising at 3, 9, 15 and so on
  bit iclk = 0;
  always #3 iclk = ~iclk;
  initial ticks = 0;
  always @(posedge iclk) ticks <= ticks + 1;
  // Writes at times other than the parent's
  initial begin
    late = 0;
    #7 late = 7;
    #0.25 late = 8;
  end
endmodule

module gen (
    output int ticks,
    output int late
);
  /*verilator hier_block*/
  bit iclk = 0;
  always #3 iclk = ~iclk;
  initial ticks = 0;
  always @(posedge iclk) ticks <= ticks + 1;
  initial begin
    late = 0;
    #7 late = 7;
    #0.25 late = 8;
  end
endmodule
