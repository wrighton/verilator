// DESCRIPTION: Verilator: Module type parameter values written apart
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module with_dpi #(
    parameter type T = byte
);
  import "DPI-C" function int dpi_f(input T x);
endmodule

module t;
  with_dpi #(int) with_int ();
  with_dpi #(bit signed [31:0]) with_vec ();
endmodule
