// DESCRIPTION: Verilator: DPI signatures naming types through class specializations
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

class Box #(
    type T
);
  typedef T value_t;
endclass

typedef Box#(int)::value_t int_t;
typedef Box#(bit signed [31:0])::value_t vec_t;

module t;
  // Each signature's C type is that of the type as written
  import "DPI-C" function int dpi_int(input int_t x);
  import "DPI-C" function int dpi_vec(input vec_t x);
  import "DPI-C" dpi_vec = function int dpi_vec_alias(input bit signed [31:0] x);
endmodule
