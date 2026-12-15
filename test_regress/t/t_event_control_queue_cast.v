// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Typed queue patterns in event controls, iff guards and wait conditions
module t;
  typedef int q_t[$];
  int q[$] = '{1, 2};
  logic clk = 0;
  int events_pattern = 0;
  initial forever begin
    @(q == q_t'{3, 2});
    ++events_pattern;
  end
  int ticks_pattern = 0;
  always @(posedge clk iff (q == q_t'{3, 2})) ++ticks_pattern;
  bit waited_pattern = 0;
  initial begin
    wait (q == q_t'{3, 5});
    waited_pattern = 1;
  end
  bit waited_keyed = 0;
  initial begin
    wait (q == q_t'{1: 5, default: 3});
    waited_keyed = 1;
  end

  initial begin
    #1 clk = 1;
    #1 clk = 0;
    q[0] = 3;
    #1 clk = 1;
    #1 clk = 0;
    q[1] = 5;
    #1 clk = 1;
    #1 clk = 0;
    `checkd(events_pattern, 2);
    `checkd(ticks_pattern, 1);
    `checkd(waited_pattern, 1);
    `checkd(waited_keyed, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
