// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An assertion control called by a process of the edge of a tick applies from that tick, also
// in a later region of its time step, as after a '#0', as attempts start in the Observed region
// (IEEE 1800-2023 20.11)

module row #(
    parameter int MODE = 0
) (
    input clk,
    input int cyc
);
  int fails = 0;
  // The attempt of each tick fails on the next
  assert property (@(posedge clk) not (nexttime 1'b1))
  else ++fails;
  initial if (MODE >= 2) $assertoff(0, row);
  always @(posedge clk) begin
    if (cyc == 1) begin
      #0;
      // Off from tick 1, or on from it
      if (MODE == 0) $assertoff(0, row);
      if (MODE == 2) $asserton(0, row);
    end
  end
  always @(posedge clk) begin
    if (cyc == 1) begin
      if (MODE == 1) $assertoff(0, row);
      if (MODE == 3) $asserton(0, row);
    end
  end
endmodule

module t (
    input clk
);
  int cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  row #(.MODE(0)) off_late (.*);
  row #(.MODE(1)) off_edge (.*);
  row #(.MODE(2)) on_late (.*);
  row #(.MODE(3)) on_edge (.*);

  always @(negedge clk) begin
    if (cyc == 4) begin
      // Of the attempts of ticks 0 to 2, failing on ticks 1 to 3
      `checkd(off_late.fails, 1);
      `checkd(off_edge.fails, 1);
      `checkd(on_late.fails, 2);
      `checkd(on_edge.fails, 2);
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
