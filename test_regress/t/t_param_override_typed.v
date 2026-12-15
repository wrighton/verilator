// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An override of a parameter declared with a data type is an assignment-like context, so its
// operands are extended to the parameter's type before operators apply (IEEE 1800-2023 10.8)

// The values folded at their own width, as for the rows only built, are narrower
// verilator lint_off WIDTHEXPAND
// verilator lint_off WIDTHTRUNC
module sub #(
    parameter int W = 8,
    parameter logic [15:0] P = '0,
    parameter logic [W-1:0] D = '0,
    parameter bit [4:0] N = 1,
    parameter logic [N-1:0] E = '0,
    parameter logic signed [15:0] S = '0,
    parameter bit [15:0] B = '0,
    parameter int I = 0,
    parameter type T = logic [3:0],
    parameter T PT = '0,
    parameter Q = 0,
    parameter real R = 0.0,
    parameter [15:0] RG = '0,
    parameter signed [15:0] SG = '0
) ();
endmodule

// A parameter of a type declared in the module
module local_type;
  typedef logic [15:0] w_t;
  parameter w_t P = '0;
endmodule

interface ifc #(
    parameter logic [15:0] P = '0
);
endinterface

class Cls #(
    parameter logic [15:0] P = '0
);
  static function logic [15:0] get();
    return P;
  endfunction
endclass

// verilator lint_on WIDTHTRUNC
// verilator lint_on WIDTHEXPAND

module t;
  localparam logic [7:0] L = 8'h00;
  localparam logic [7:0] L1 = 8'h01;
  localparam logic signed [7:0] SL = -8'sd1;
  localparam int K = 2;
  localparam logic [2:0] L3 = 3'b110;
  typedef logic [7:0] u8_t;
  typedef Cls#(.P(~L1)) cls_t;

  sub #(.P(~L)) u_not ();
  sub #(.P(~u8_t'{default: 1'b0})) u_pattern ();
  sub #(.P(-L1)) u_negate ();
  sub #(
      .B(L1 << 8),
      .I(~L)
  ) u_shift ();
  sub #(
      .S(SL),
      .P(L1 - 2)
  ) u_signed ();
  sub #(~L) u_ordered ();
  // A type depending on another value, in either order
  sub #(
      .W(K * 8),
      .D(~L)
  ) u_dep_first ();
  sub #(
      .D(~L),
      .W(K * 8)
  ) u_dep_last ();
  // A type depending on another value that is itself extended first
  sub #(
      .N(~L3),
      .E(~L)
  ) u_dep_typed_first ();
  sub #(
      .E(~L),
      .N(~L3)
  ) u_dep_typed_last ();
  sub #(
      .T(logic [11:0]),
      .PT(~L)
  ) u_type ();
  ifc #(.P(~L)) u_ifc ();
  // A virtual interface of the same specialization as the instance
  virtual ifc #(.P(~L)) vif = u_ifc;
  // Without a data type, the value is of its own type; a real is not extended
  sub #(
      .Q(~L),
      .R(~L)
  ) u_untyped ();
  // A parameter with only a range or signing is not of a declared data type (IEEE 1800-2023
  // 6.20.2), whose overrides 10.8 does not clearly list; a disputed reading, so only built
  sub #(
      .RG(~L),
      .SG(~L)
  ) u_range ();
  // A type declared in the module is not known where its override is evaluated, so only built
  local_type #(.P(~L)) u_local ();
  // A defparam, which 10.8 does not list, so only built
  sub u_defparam ();
  defparam u_defparam.P = ~L;

  initial begin
    `checkh(u_not.P, 16'hffff);
    `checkh(u_pattern.P, 16'hffff);
    `checkh(u_negate.P, 16'hffff);
    `checkh(u_shift.B, 16'h0100);
    `checkh(u_shift.I, 32'hffffffff);
    `checkh(u_signed.S, 16'hffff);
    `checkh(u_signed.P, 16'hffff);
    `checkh(u_ordered.W, 32'hffffffff);
    `checkh(u_dep_first.D, 16'hffff);
    `checkh(u_dep_last.D, 16'hffff);
    `checkh(u_type.PT, 12'hfff);
    `checkh(u_ifc.P, 16'hffff);
    `checkh(vif.P, 16'hffff);
    `checkh(u_dep_typed_first.N, 5'd25);
    `checkh(25'(u_dep_typed_first.E), 25'h1ffffff);
    `checkh(u_dep_typed_last.N, 5'd25);
    `checkh(25'(u_dep_typed_last.E), 25'h1ffffff);
    `checkh(Cls#(~L)::get(), 16'hffff);
    `checkh(Cls#(.P(-L1))::get(), 16'hffff);
    `checkh(cls_t::get(), 16'hfffe);
    `checkh(u_untyped.Q, 8'hff);
    `checkh(u_untyped.R, 255.0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
