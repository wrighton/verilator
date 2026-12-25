// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The outputs of a block after a VPI deposit, force or release in the time step of its clock
// edge, at which a class method writes a variable that they depend on
module sub (
    input logic clk,
    input logic [6:0] d,
    output logic [6:0] o
);
  // verilator hier_block
  // verilator lint_off MULTIDRIVEN
  logic [6:0] sum = 7'h0;
  logic [6:0] dep  /*verilator public_flat_rw*/ = 7'h0;
  logic [6:0] net  /*verilator public_flat_rw*/  /*verilator forceable*/;
  class Acc;
    function void add(input logic [6:0] value);
      sum = sum + value;
    endfunction
  endclass
  Acc acc;
  initial acc = new;
  always @(posedge clk) acc.add(d);
  assign net = ~d;
  assign o = sum ^ dep ^ net;
endmodule

module t (
    input logic clk,
    input logic [6:0] d,
    output logic [6:0] o
);
  // Computed again at each clock edge, mostly to the same value
  logic hold = 1'b0;
  always_ff @(posedge clk) hold <= &d[6:4];
  sub u (
      .clk,
      .d(d ^ {6'h0, hold}),
      .o
  );
endmodule
