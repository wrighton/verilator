// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An always_comb filling an array from the elements before is no combinational cycle, also
// after one with a loop too long to run through
module t (
    input logic [7:0] a,
    input logic [7:0] b,
    output logic [7:0] y_long,
    output logic [7:0] y_one,
    output logic [7:0] y[300]
);
  // verilator lint_off UNOPTFLAT
  logic [7:0] x_long[2000000];
  // verilator lint_on UNOPTFLAT
  always_comb begin
    x_long[0] = a;
    for (int i = 1; i < 2000000; ++i) x_long[i] = x_long[i-1] + b;
    y_long = x_long[1999999];
  end

  logic [7:0] x_one[50000];
  always_comb begin
    x_one[0] = a;
    for (int i = 1; i < 50000; ++i) x_one[i] = x_one[i-1] + b;
    y_one = x_one[49999];
  end

  for (genvar g = 0; g < 300; ++g) begin : gen_g
    logic [7:0] x[200];
    always_comb begin
      x[0] = a;
      for (int i = 1; i < 200; ++i) x[i] = x[i-1] + b;
      y[g] = x[199];
    end
  end
endmodule
