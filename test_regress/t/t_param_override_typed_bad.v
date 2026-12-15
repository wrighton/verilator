// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The errors of a parameter's type are reported once for an override of it
// verilog_format: off
package pkg;
  typedef enum logic [15:0] {Z = 0, MAX = 16'hffff} e_t;
endpackage
// verilog_format: on

module sub #(
    parameter logic [64'h1_0000_000f:64'h1_0000_0000] P = '0
) ();
endmodule

// A value read by another's type keeps its own value, so warnings on it
module dep #(
    parameter bit [3:0] W = 0,
    parameter logic [W+7:0] P = '0
) ();
endmodule

// A value of another type is not assigned an enum's
module en #(
    parameter pkg::e_t P = pkg::Z
) ();
endmodule

// Also through a type parameter's enum default
module en_type #(
    parameter type T = pkg::e_t,
    parameter T P = T'(0)
) ();
endmodule

module t;
  sub #(.P(~8'h0)) u_sub ();
  dep #(
      .W(8'd16),
      .P(~8'h0)
  ) u_dep ();
  en #(.P(~8'h0)) u_en ();
  en_type #(.P(~8'h0)) u_en_type ();
endmodule
