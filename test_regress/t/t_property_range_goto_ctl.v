// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The attempts of a bounded ranged cycle delay before a goto repetition, also under
// 'throughout', under assertion controls on a clock edge, scoped and global: a control applies
// to the attempts starting after the edge, and $assertkill ends the attempts already started,
// also stopping the checks until $asserton (IEEE 1800-2023 20.11). The counts of the failures
// up to cycle 280 are those of a per-attempt reference model over the same stimulus.

module sub (
    input clk,
    input int cyc,
    input logic a,
    input logic b,
    input logic c
);
  int fails[2];
  assert property (@(posedge clk) c |-> ##[1:3] (a ##1 b [-> 1]))
  else if (cyc <= 280) ++fails[0];
  assert property (@(posedge clk) c |-> ##[1:3] (a throughout b [-> 1]))
  else if (cyc <= 280) ++fails[1];
endmodule

module t;
  bit clk = 0;
  always #5 clk = ~clk;
  int cyc = 0;
  bit [63:0] crc = 64'h5aef0c8d_d70a4497;
  wire a = crc[0] | crc[1], b = crc[3] & crc[4], c = crc[5] ^ crc[7];
  sub p (.*);
  sub q (.*);
  always @(posedge clk) begin
    cyc <= cyc + 1;
    crc <= {crc[62:0], crc[63] ^ crc[2] ^ crc[0]};
    if (cyc == 100) $assertkill(0, t.p);
    if (cyc == 150) $assertoff(0, t.p);
    if (cyc == 200) $asserton(0, t.p);
    if (cyc == 250) $assertkill;
    if (cyc == 260) $asserton;
  end
  always @(negedge clk) begin
    if (cyc == 300) begin
      if (p.fails[0] != 5 || p.fails[1] != 23) $stop;
      if (q.fails[0] != 12 || q.fails[1] != 46) $stop;
      $write("*-* All Finished *-*\n");
      $finish;
    end
  end
endmodule
