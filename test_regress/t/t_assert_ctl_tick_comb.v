// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An assertion control called in the time step of a tick, before it or by a process of its edge,
// applies from that tick (IEEE 1800-2023 20.11); a combinational and a final block may call one

module t;
  logic clk = 0;
  bit a = 1;
  // Varying, but 0 until after the end of the simulation, unlike a constant
  bit b = 0;
  initial #1000 b = 1;
  bit on = 1;
  bit off_at_edge = 0;

  // Only the attempt of the first tick starts, pending at the end, where it fails
  assert property (@(posedge clk) not (a |-> ##3 b))
  else $display("[%0t] negated implication failed", $time);

  // Their attempts never pend at the end, nor fail; a kill, a runtime control, or a task with a
  // nonblocking assignment or a timing control in a fail action, which also runs at the end, builds
  int ct = 4;
  bit q = 0;
  task automatic set_q;
    q <= 1;
  endtask
  task automatic wait_q;
    #1 q = 0;
  endtask
  assert property (@(posedge clk) not (a |-> b))
  else $assertkill;
  assert property (@(posedge clk) not (a |-> b))
  else $assertcontrol(ct);
  assert property (@(posedge clk) not (a |-> b))
  else set_q();
  assert property (@(posedge clk) not (a |-> b))
  else wait_q();

  always_comb begin
    if (on) $asserton;
    else $assertoff;
  end

  always @(posedge clk) begin
    if (off_at_edge) $assertoff;
  end

  final $assertoff;

  initial begin
    #1 clk = 1;
    #1 clk = 0;
    // Off by a call in the time step of the tick, before it
    #1 $assertoff;
    clk = 1;
    #1 clk = 0;
    $asserton;
    // Off by a process of the edge of the tick
    off_at_edge = 1;
    #1 clk = 1;
    #1 clk = 0;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
