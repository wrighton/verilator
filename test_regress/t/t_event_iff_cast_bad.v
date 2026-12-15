// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The 'iff' condition of an event control is evaluated when the event occurs
// (IEEE 1800-2023 9.4.2.3), when a bit-stream cast of a queue to a fixed-size type in it checks
// the queue's size (6.24.3): the queue has another size at the edge.
module t;
  typedef int a_t[2];
  int q[$] = '{3, 2};
  logic clk = 1'b0;
  int ticks = 0;

  always @(posedge clk iff (a_t'(q) == a_t'{3, 2})) ticks = ticks + 1;

  initial begin
    #1 q.push_back(7);
    #1 $write("Before the edge\n");
    #1 clk = 1'b1;
    #1 $write("After the edge, %0d ticks\n", ticks);
    $finish;
  end
endmodule
