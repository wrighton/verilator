// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Upwards references (IEEE 1800-2023 23.8) from a module under one instance shared by two
// specializations of a wrapper

module t;
  wide_wrapper #(.P(4'd3)) wa ();
  wide_wrapper #(.P(8'd5)) wb ();
endmodule

module wide_leaf;
  int sized;
  initial begin
    sized = int'(wide_mid.P);  // Width differs
  end
endmodule

module wide_mid #(
    parameter P = 4'd3
);
  wide_leaf l ();
endmodule

module wide_wrapper #(
    parameter P = 4'd3
);
  wide_mid #(.P(P)) m ();
endmodule
