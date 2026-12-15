// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An iff condition with a side effect warns where it is evaluated more than once for each
// occurrence of its event, and only there.
module t;
  class Holder;
    bit v = 1'b1;
  endclass

  logic clk = 1'b0;
  Holder h = new;
  bit [64:0] wide = 0;
  int q[$];
  int n = 0;

  // The operand that decides whether a reference that may be null is read
  always @(posedge clk iff ((q.pop_front() == 1) && h.v)) n = n + 1;
  always @(posedge clk iff ((q.pop_front() == 1) ? h.v : wide[0])) n = n + 1;
  // A side effect in an operand of an operation on values wider than 64 bits
  always @(posedge clk iff (wide + 65'(q.pop_front()) != 0)) n = n + 1;
  // The event of a clocking block that a cycle delay waits for, which the block may also evaluate
  default clocking cb @(posedge clk iff (q.pop_front() == 2));
  endclocking
  initial
    forever begin
      ##1;
      n = n + 1;
    end
  // Evaluated once for each event
  always @(posedge clk iff (h.v && (q.pop_front() == 1))) n = n + 1;
  always @(posedge clk iff ((q.pop_front() == 1) & h.v)) n = n + 1;
  always @(posedge clk iff ((wide != 0) && (q.pop_front() == 1))) n = n + 1;
  always @(posedge clk iff (q.pop_front() == 1)) n = n + 1;

  initial begin
    #1 clk = 1'b1;
    #1 $write("%0d\n", n);
    $finish;
  end
endmodule
