// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Type queries of members of interface instances, also nested in other interface instances or
// reached through an interface port, folded before the instances are specialized, read the type
// of the instance queried. Each case is compiled alone (see the .py), as the specializations
// another case makes would hide what it checks.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface inner_if #(
    parameter int N = 2
);
  typedef enum logic [N-1:0] {
    Zero = 0,
    One = 1
  } e_t;
  e_t v = One;
endinterface

interface outer_if #(
    parameter int M = 4
);
  inner_if inner ();
  inner_if #(M) innerm ();
  inner_if arr[0:1] ();
endinterface

interface outer3_if;
  inner_if #(3) inner ();
  inner_if #(3) arr[0:1] ();
endinterface

// Cases of a member type the same in every instance
`ifdef T_LOCALPARAM_FIXED
`define T_FIXED_QUERY
`elsif T_PKG_CLASS
`define T_FIXED_QUERY
`elsif T_LOCAL_ALIAS
`define T_FIXED_QUERY
`elsif T_UNPACKED_FIXED
`define T_FIXED_QUERY
`endif

package query_pkg;
  class holder;
    typedef logic [2:0] word_t;
  endclass
  typedef logic [2:0] word_t;
  typedef enum logic [2:0] {
    A = 1,
    B = 2
  } enum_t;
endpackage

interface bus_fixed_if #(
    parameter int N = 2
) (
    input logic clk
);
  localparam int W = 3;
  typedef logic [2:0] word_t;
`ifdef T_PKG_TYPE
  query_pkg::word_t data;
`elsif T_PKG_CLASS
  logic [$bits(query_pkg::holder::word_t)-1:0] data;
`elsif T_LOCAL_ALIAS
  logic [$bits(word_t)-1:0] data;
`elsif T_UNPACKED_FIXED
  logic data[3];
`elsif T_PKG_ENUM
  query_pkg::enum_t data;
`elsif T_PACKED_FIXED
  logic [0:0][2:0] data;
`else
  logic [W-1:0] data;
`endif
endinterface

interface outer_param_index_if #(
    parameter int L = 0,
    parameter int R = 1
);
  inner_if #(3) arr[L:R] ();
endinterface

interface outer_index_if;
  inner_if #(3) multi[0:1][2:1] ();
  inner_if #(3) neg[-1:0] ();
  inner_if #(3) wide[1000000000:1000000001] ();
endinterface

interface bus_if (
    input logic clk
);
  logic [2:0] data;
endinterface

interface bus_p_if #(
    parameter int N = 2
) (
    input logic clk
);
  logic [2:0] data;
endinterface

interface bus_e_if (
    input logic clk
);
  typedef enum logic [2:0] {
    Off,
    On
  } e_t;
  e_t data = On;
endinterface

`ifdef T_PORT
// Through an interface port, of instances with and without parameters
module sub (
    outer_if p
);
  localparam type QP = type(p.inner.v);
  localparam type QM = type(p.innerm.v);
  if ($bits(QP) == 2) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
  if ($bits(QM) == 5) begin : gm
    localparam int Good = 1;
  end
  else begin : gm
    localparam int Good = 0;
  end
endmodule
`endif

`ifdef T_MODULE_PATH
// Through a module instance with its defaults
module holder;
  inner_if in ();
endmodule
`endif

`ifdef T_NONDEFAULT_PORT
// Through an interface port, of an instance given parameters, besides an instance with defaults
module sub3 (
    outer3_if p
);
  localparam type Q = type(p.inner.v);
  localparam int NQ = $bits(Q);
  if (NQ == 3) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
endmodule
`endif

module t;
`ifdef T_VALUE_PARAM
  // A value parameter reading a type parameter
  outer_if u ();
  localparam type Q = type(u.inner.v);
  localparam int NQ = $bits(Q);
  if (NQ == 2) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_LOCAL
  // An interface instance of this module
  inner_if u ();
  localparam type Q = type(u.v);
  localparam int NQ = $bits(Q);
  if (NQ == 2) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_TYPEDEF
  // A typedef of a type query
  outer_if u ();
  typedef type(u.inner.v) Q;
  localparam int NQ = $bits(Q);
  if (NQ == 2) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_ARRAY
  // An element of a nested interface instance array
  outer_if u ();
  localparam type Q = type(u.arr[1].v);
  if ($bits(Q) == 2) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_PORT
  // Through an interface port
  outer_if #(5) u ();
  sub s (.p(u));
  initial begin
    #1;
    `checkd(s.g.Good, 1);
    `checkd(s.gm.Good, 1);
  end
`elsif T_GEN_PIN
  // An instance with its defaults whose pin is through the generate block its query selects
  bus_if ub (g.clk);
  if ($bits(ub.data) == 3) begin : g
    logic clk = 0;
    localparam int Good = 1;
  end
  else begin : g
    logic clk = 0;
    localparam int Good = 0;
  end
`elsif T_NONDEFAULT
  // An instance given parameters, besides an instance with defaults
  inner_if dflt ();
  inner_if #(3) u ();
  localparam type Q = type(u.v);
  localparam int NQ = $bits(Q);
  if (NQ == 3) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_NONDEFAULT_NESTED
  // A nested instance given parameters, besides an instance with defaults
  inner_if dflt ();
  outer3_if u ();
  localparam type Q = type(u.inner.v);
  localparam int NQ = $bits(Q);
  if (NQ == 3) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_NONDEFAULT_INDEX
  // An element of a nested interface instance array given parameters
  outer3_if u ();
  localparam type Q = type(u.arr[1].v);
  if ($bits(Q) == 3) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_INDEX_MULTI
  // An element of a nested multidimensional interface instance array given parameters
  outer_index_if u ();
  localparam type Q = type(u.multi[1][2].v);
  if ($bits(Q) == 3) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_INDEX_NEG
  // A negative index
  outer_index_if u ();
  localparam type Q = type(u.neg[-1].v);
  if ($bits(Q) == 3) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_INDEX_WIDE
  // An index of ten digits
  outer_index_if u ();
  localparam type Q = type(u.wide[1000000001].v);
  if ($bits(Q) == 3) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_NONDEFAULT_PORT
  inner_if dflt ();
  outer3_if u ();
  sub3 s (u);
  initial begin
    #1;
    `checkd(s.g.Good, 1);
  end
`elsif T_SELF_PIN
  // An instance with its defaults whose pin is through the generate block a query of its
  // interface's own type selects
  bus_e_if ub (g.clk);
  localparam type Q = type(ub.data);
  if ($bits(Q) == 3) begin : g
    logic clk = 0;
    localparam int Good = 1;
  end
  else begin : g
    logic clk = 0;
    localparam int Good = 0;
  end
`elsif T_CONST_FUNC
  // A constant function reading the type, besides an instance given parameters
  inner_if #(3) other ();
  outer_if u ();
  localparam type Q = type(u.inner.v);
  function automatic int get_size();
    return $bits(Q);
  endfunction
  localparam int NQ = get_size();
  if (NQ == 2) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_CONST_FUNC_PIN
  // A constant function reading the type of an instance given parameters, whose pin is through
  // the generate block the function selects, of a type neither changes
  bus_p_if #(5) ub (g.clk);
  localparam type Q = type(ub.data);
  function automatic int width_of_q();
    return $bits(Q);
  endfunction
  if (width_of_q() == 3) begin : g
    logic clk = 0;
    localparam int Good = 1;
  end
  else begin : g
    logic clk = 0;
    localparam int Good = 0;
  end
`elsif T_PKG_TYPE
  // A member of a type declared in a package, read through a constant function, of an instance
  // given parameters whose pin is through the generate block the function selects
  bus_fixed_if #(5) ub (g.clk);
  localparam type Q = type(ub.data);
  function automatic int width_of_q();
    return $bits(Q);
  endfunction
  if (width_of_q() == 3) begin : g
    logic clk = 0;
    localparam int Good = 1;
  end
  else begin : g
    logic clk = 0;
    localparam int Good = 0;
  end
`elsif T_PKG_ENUM
  // The same of an enum declared in a package, keeping its type
  bus_fixed_if #(5) ub (g.clk);
  localparam type Q = type(ub.data);
  function automatic int width_of_q();
    return $bits(Q);
  endfunction
  if (width_of_q() == 3) begin : g
    logic clk = 0;
    localparam int Good = 1;
  end
  else begin : g
    logic clk = 0;
    localparam int Good = 0;
  end
  initial begin
    Q q;
    q = query_pkg::B;
    `checkd(q, query_pkg::B);
  end
`elsif T_PACKED_FIXED
  // The same of a multidimensional packed type of constant ranges
  bus_fixed_if #(5) ub (g.clk);
  localparam type Q = type(ub.data);
  function automatic int width_of_q();
    return $bits(Q);
  endfunction
  if (width_of_q() == 3) begin : g
    logic clk = 0;
    localparam int Good = 1;
  end
  else begin : g
    logic clk = 0;
    localparam int Good = 0;
  end
`elsif T_FIXED_QUERY
  // The same of a type sized by a constant local parameter, by the width of a class typedef in a
  // package, or by the width of a typedef of the interface, or an unpacked array of constant
  // range
  bus_fixed_if #(5) ub (g.clk);
  localparam type Q = type(ub.data);
  function automatic int width_of_q();
    return $bits(Q);
  endfunction
  if (width_of_q() == 3) begin : g
    logic clk = 0;
    localparam int Good = 1;
  end
  else begin : g
    logic clk = 0;
    localparam int Good = 0;
  end
`elsif T_INDEX_PARAM_NEG
  // An element of a nested interface instance array of negative parameter bounds
  outer_param_index_if #(-5, -4) u ();
  localparam type Q = type(u.arr[-5].v);
  if ($bits(Q) == 3) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_PIN_PARAM
  // The same through a type parameter read in the generate condition
  bus_p_if #(5) ub (g.clk);
  localparam type Q = type(ub.data);
  if ($bits(Q) == 3) begin : g
    logic clk = 0;
    localparam int Good = 1;
  end
  else begin : g
    logic clk = 0;
    localparam int Good = 0;
  end
`elsif T_MODULE_PATH
  // Through a module instance, besides an instance given parameters
  holder h ();
  inner_if #(3) other ();
  localparam type Q = type(h.in.v);
  if ($bits(Q) == 2) begin : g
    localparam int Good = 1;
  end
  else begin : g
    localparam int Good = 0;
  end
`elsif T_PIN_VALUE
  // A value reading the type of an instance given parameters, whose pin is through the generate
  // block the value selects
  bus_p_if #(5) ub (g.clk);
  localparam type Q = type(ub.data);
  localparam int NQ = $bits(Q);
  if (NQ == 3) begin : g
    logic clk = 0;
    localparam int Good = 1;
  end
  else begin : g
    logic clk = 0;
    localparam int Good = 0;
  end
`elsif T_SHADOW
  // A query declared here, read in a generate block declaring another instance of the name
  inner_if u ();
  localparam type Q = type(u.v);
  if (1) begin : enclosing
    inner_if #(3) u ();
    if ($bits(Q) == 2) begin : g
      localparam int Good = 1;
    end
    else begin : g
      localparam int Good = 0;
    end
  end
  initial begin
    #1;
    `checkd(enclosing.g.Good, 1);
  end
`elsif T_FORWARD_SHADOW
  // A query declared after a generate block that reads it and declares another instance of
  // the name
  inner_if u ();
  if (1) begin : enclosing
    inner_if #(3) u ();
    if ($bits(Q) == 2) begin : g
      localparam int Good = 1;
    end
    else begin : g
      localparam int Good = 0;
    end
  end
  localparam type Q = type(u.v);
  Q y;
  initial begin
    #1;
    y = u.v;
    `checkd(enclosing.g.Good, 1);
    `checkd($bits(y), 2);
  end
`elsif T_FORWARD_SHADOW_BLOCK
  // The same with the query declared in a generate block
  inner_if #(4) u ();
  if (1) begin : outer
    inner_if u ();
    if (1) begin : enclosing
      inner_if #(3) u ();
      if ($bits(Q) == 2) begin : g
        localparam int Good = 1;
      end
      else begin : g
        localparam int Good = 0;
      end
    end
    localparam type Q = type(u.v);
  end
  initial begin
    #1;
    `checkd(outer.enclosing.g.Good, 1);
  end
`endif

  initial begin
    #2;
`ifndef T_PORT
`ifndef T_NONDEFAULT_PORT
`ifndef T_SHADOW
`ifndef T_FORWARD_SHADOW
`ifndef T_FORWARD_SHADOW_BLOCK
    `checkd(g.Good, 1);
`endif
`endif
`endif
`endif
`endif
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
