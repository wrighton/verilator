// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A concurrent assertion of a hierarchical block fails at the clock at which another block runs
// $finish

module checks (
    input logic clk,
    input int cyc
);  /*verilator hier_block*/
  a :
  assert property (@(posedge clk) cyc != 3)
  else $error("Fails");
endmodule

module ends (
    input logic clk,
    input int cyc
);  /*verilator hier_block*/
  always @(posedge clk) if (cyc == 3) $finish;
endmodule

module t;
  bit clk = 0;
  int cyc = 0;

  always #5 clk = ~clk;
  always @(posedge clk) cyc <= cyc + 1;

  checks u_checks (
      .clk(clk),
      .cyc(cyc)
  );
  ends u_ends (
      .clk(clk),
      .cyc(cyc)
  );
endmodule
