// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Compilation-unit declarations reading a member of an instance through a hierarchical name
localparam int unit_width = $bits($root.t.uu.width_source);
function automatic int unit_width_of();
  return $bits($root.t.uu.width_source);
endfunction
function automatic int unit_param_width();
  return unit_width;
endfunction

package unit_pkg;
  function automatic int width();
    return $unit::unit_param_width();
  endfunction
  function automatic int width_of(input int a);
    return a + 1;
  endfunction
endpackage

// Members sized through them, through a package function calling them, or by a package function
interface unit_if #(
    parameter int N = 1
) (
    input logic clk
);
  logic [N-1:0] width_source;
  logic [unit_width_of()-1:0] data_fn;
  logic [unit_width-1:0] data_lp;
  logic [unit_pkg::width()-1:0] data_pkg;
  logic [unit_pkg::width_of(2)-1:0] data_pkg_fixed;
endinterface

// A member sized by a type of a class declared in the interface, which reads its parameter
interface shape_if #(
    parameter int N = 2
) (
    input logic clk
);
  class Holder;
    typedef logic [N-1:0] word_t;
  endclass
  logic [$bits(Holder::word_t)-1:0] data;
endinterface

// A member sized by a local parameter whose own data type reads the parameter
interface typed_if #(
    parameter int N = 1
) (
    input logic clk
);
  localparam logic [N-1:0] W = 0;
  logic [$bits(W)-1:0][1:0] data;
endinterface

// A member sized by the width of a local parameter whose data type reads the parameter
interface chain_if #(
    parameter int N = 4
) (
    input logic clk
);
  localparam logic [N-1:0] A = '1;
  localparam int W = $bits(A);
  logic [W-1:0] data;
endinterface

// A member sized by a local parameter of a type parameter's type
interface typed_param_if #(
    parameter type T = logic [3:0]
) (
    input logic clk
);
  localparam T W = '1;
  logic [W:0] data;
endinterface

// A member sized by a function whose formal's data type, or default, reads the parameter
interface func_if #(
    parameter int N = 1
) (
    input logic clk
);
  function automatic int width_of_formal(input logic [N-1:0] a = 0);
    return $bits(a);
  endfunction
  function automatic int width_of_default(input int a = N);
    return a;
  endfunction
  logic [width_of_formal()-1:0] data;
  logic [width_of_default()-1:0] data2;
endinterface

module t;
  // Queried through a constant function, of an instance whose pin is through the generate block
  // the function selects
  shape_if #(5) u (g.clk);
  localparam type Q = type(u.data);
  function automatic int width_of_q();
    return $bits(Q);
  endfunction
  if (width_of_q() == 5) begin : g
    logic clk = 0;
  end
  else begin : g
    logic clk = 0;
  end
  typed_if #(2) ut (gt.clk);
  localparam type QT = type(ut.data);
  function automatic int width_of_qt();
    return $bits(QT);
  endfunction
  if (width_of_qt() == 4) begin : gt
    logic clk = 0;
  end
  else begin : gt
    logic clk = 0;
  end
  chain_if #(2) uc (gc.clk);
  localparam type QC = type(uc.data);
  if ($bits(QC) == 2) begin : gc
    logic clk = 0;
  end
  else begin : gc
    logic clk = 0;
  end
  typed_param_if #(logic [1:0]) up (gp.clk);
  localparam type QP = type(up.data);
  if ($bits(QP) == 4) begin : gp
    logic clk = 0;
  end
  else begin : gp
    logic clk = 0;
  end
  unit_if #(2) uu (gu.clk);
  localparam type QU1 = type(uu.data_fn);
  localparam type QU2 = type(uu.data_lp);
  localparam type QU3 = type(uu.data_pkg);
  localparam type QU4 = type(uu.data_pkg_fixed);
  if ($bits(QU1) == 2 && $bits(QU2) == 2 && $bits(QU3) == 2 && $bits(QU4) == 3) begin : gu
    logic clk = 0;
  end
  else begin : gu
    logic clk = 0;
  end
  func_if #(2) uf (gf.clk);
  localparam type QF = type(uf.data);
  localparam type QF2 = type(uf.data2);
  if ($bits(QF) == 2 && $bits(QF2) == 2) begin : gf
    logic clk = 0;
  end
  else begin : gf
    logic clk = 0;
  end
endmodule
