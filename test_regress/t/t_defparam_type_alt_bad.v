// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// A defparam cannot set a type parameter (IEEE 1800-2023 6.20.3), also when another
// generate alternative's instance of the name has a value parameter of the name, nor give a
// data type. Reported for the alternative elaborated.

package pkg;
  typedef logic [8:0] nine_t;
endpackage

module tsub #(
    parameter type T = int
);
  T v;
endmodule

module vsub #(
    parameter int T = 11
);
endmodule

module t;
  typedef logic [4:0] my_t;
  if (0) begin : g_vt
    vsub u ();
  end else begin : g_vt
    tsub u ();
  end
  defparam g_vt.u.T = 7;  // Bad
  if (1) begin : g_tv
    tsub u ();
  end else begin : g_tv
    vsub u ();
  end
  defparam g_tv.u.T = 7;  // Bad
  // A data type, of a package or not, in both orders
  if (1) begin : g_pvt
    vsub u ();
  end else begin : g_pvt
    tsub u ();
  end
  defparam g_pvt.u.T = pkg::nine_t;  // Bad, data type for a value parameter
  if (0) begin : g_ptv
    tsub u ();
  end else begin : g_ptv
    vsub u ();
  end
  defparam g_ptv.u.T = pkg::nine_t;  // Bad, data type for a value parameter
  if (0) begin : g_tvt
    vsub u ();
  end else begin : g_tvt
    tsub u ();
  end
  defparam g_tvt.u.T = pkg::nine_t;  // Bad, type parameter
  if (1) begin : g_ttv
    tsub u ();
  end else begin : g_ttv
    vsub u ();
  end
  defparam g_ttv.u.T = pkg::nine_t;  // Bad, type parameter
  if (1) begin : g_mv
    vsub u ();
  end else begin : g_mv
    tsub u ();
  end
  defparam g_mv.u.T = my_t;  // Bad, data type for a value parameter
  if (0) begin : g_mt
    vsub u ();
  end else begin : g_mt
    tsub u ();
  end
  defparam g_mt.u.T = my_t;  // Bad, type parameter
  vsub v1 ();
  defparam v1.T = pkg::nine_t;  // Bad, data type for a value parameter
  vsub v2 ();
  defparam v2.T = my_t;  // Bad, data type for a value parameter
endmodule
