// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

interface ifc (
    input logic clk,
    input logic a
);
  clocking cb @(posedge clk);
    output a;
  endclocking
endinterface

module sub (
    output logic x
);
  assign x = 1'bz;
endmodule

module t;
  logic clk = 0;
  always #5 clk = ~clk;

  // Variable with two continuous drivers (IEEE 6.5)
  logic a;
  sub s0 (.x(a));
`ifdef ASSIGN_Z
  assign a = 1'bz;
`else
  sub s1 (.x(a));
`endif
  ifc i (.clk(clk), .a(a));
endmodule
