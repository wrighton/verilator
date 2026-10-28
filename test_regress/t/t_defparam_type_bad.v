// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// A defparam cannot set a type parameter (IEEE 1800-2023 6.20.3), nor give a data type

module tsub #(
    parameter type T = int
);
  T v;
endmodule

module vsub #(
    parameter int W = 8
);
endmodule

module t;
  typedef logic [4:0] my_t;
  typedef logic [8:0] my9_t;
  tsub u1 ();
  defparam u1.T = my_t;  // Bad
  tsub u2 ();
  defparam u2.T = my_t;  // Bad
  defparam u2.T = my9_t;  // Bad
  tsub #(.T(my9_t)) u3 ();
  defparam u3.T = my_t;  // Bad, also with a parameter value assignment
  // A data type for a value parameter (see also t_defparam_type_alt_bad)
  vsub v2 ();
  defparam v2.W = my_t;  // Bad, also replaced by a later defparam
  defparam v2.W = 4;
endmodule
