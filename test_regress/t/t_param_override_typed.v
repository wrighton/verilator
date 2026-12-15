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
package pkg;
  typedef logic [15:0] w_t;
  typedef enum logic [15:0] {
    E_ZERO = 0,
    E_ONES = 16'hffff
  } e_t;
  typedef struct packed {
    logic [15:0] a;
    logic [7:0] b;
  } s_t;
endpackage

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
    parameter signed [15:0] SG = '0,
    parameter [3:0][3:0] MD = '0,
    parameter logic [3:0][3:0] MX = '0,
    parameter pkg::w_t TW = '0,
    parameter pkg::s_t ST = '0
) ();
endmodule

// A parameter whose type reads another's value, of that one's type
module dep_trunc #(
    parameter bit [3:0] W = 0,
    parameter logic [W+7:0] P = '0
) ();
endmodule

// The same through a parameter's default
module dep_default #(
    parameter bit [4:0] N = 1,
    parameter int W = N,
    parameter logic [W-1:0] P = '0
) ();
endmodule

// The same through a type parameter's default
module dep_type #(
    parameter bit [4:0] N = 8,
    parameter type T = logic [N-1:0],
    parameter T P = '0
) ();
endmodule

// The same through the width of another parameter
module dep_bits #(
    parameter bit [4:0] N = 1,
    parameter logic [N-1:0] X = '0,
    parameter logic [$bits(X)-1:0] P = '0
) ();
endmodule

// The same through the width of another parameter of its declared type, not its default's
module dep_default_width #(
    parameter int X = 8'd1,
    parameter logic [$bits(X)-1:0] W = '0,
    parameter logic [W[8:0]+7:0] P = '0
) ();
endmodule

// A real value read by another's type is converted to its integral type there
// (IEEE 1800-2023 6.12.2)
module dep_real #(
    parameter bit [3:0] W = 0,
    parameter logic [$rtoi(W)+7:0] P = '0
) ();
endmodule

// A range with a signed bound
module signed_range #(
    parameter logic [4'shf:4'hf] P = '0
) ();
endmodule

// Of a type parameter whose enum default is overridden by another type
module enum_default #(
    parameter type T = pkg::e_t,
    parameter T P = T'(0)
) ();
endmodule

// A string value read by another's type is not an integral value
module str_dep #(
    parameter string STR = "abcd",
    parameter logic [$bits(STR)+7:0] P = '0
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

// A class whose type parameter's default reads a value parameter
class ClsType #(
    parameter int I = 0,
    parameter type T = logic [I:0]
);
  static function int get();
    return I;
  endfunction
endclass

// A class whose parameter's range reads another value parameter
class ClsRange #(
    parameter int I = 0,
    parameter logic [I:0] P = '0
);
  static function logic [31:0] get();
    return 32'(P);
  endfunction
endclass

// A class whose type parameter's default reads a ranged value parameter
class ClsRangeType #(
    parameter bit [4:0] N = 1,
    parameter type T = logic [N-1:0]
);
  static function logic [4:0] n();
    return N;
  endfunction
  static function int bits();
    return $bits(T);
  endfunction
endclass

// Classes whose type parameter's default reads an int parameter, each referenced with a typed
// and a constant value of the same parameter value, in either order
class ClsShare1 #(
    parameter int I = 0,
    parameter type T = logic [I:0]
);
  static function int bits();
    return $bits(T);
  endfunction
endclass
class ClsShare2 #(
    parameter int I = 0,
    parameter type T = logic [I:0]
);
  static function int bits();
    return $bits(T);
  endfunction
endclass

class ClsShare3 #(
    parameter int I = 0,
    parameter type T = logic [I:0]
);
  static function int bits();
    return $bits(T);
  endfunction
endclass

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
  localparam logic [7:0] X8 = 8'h80;
  localparam logic signed [7:0] LS = -8'sd2;
  localparam pkg::s_t CFG = '{a: 16'h5, b: 8'h4};
  typedef logic [7:0] u8_t;
  typedef Cls#(.P(~L1)) cls_t;
  // Also through a type reference
  typedef ClsShare3#(.I(~L3)) cls_share_t;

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
  sub #(.MX(~L)) u_packed ();
  // A variable's value, signed or a member, is extended as assigned already
  sub #(
      .P(LS),
      .I(CFG.b)
  ) u_var ();
  // verilator lint_off WIDTHEXPAND
  sub #(
      .TW(~L),
      .ST('{a: ~L, b: 8'h1})
  ) u_typedef ();
  // verilator lint_on WIDTHEXPAND
  dep_type #(
      .P(~L),
      .N(~L3)
  ) u_dep_type_last ();
  dep_type #(
      .N(~L3),
      .P(~L)
  ) u_dep_type_first ();
  dep_bits #(
      .P(~L),
      .N(~L3)
  ) u_dep_bits ();
  // A value read by another's type is of its own type there, in either order, also through
  // a default
  dep_trunc #(
      .W(8'd16),
      .P(X8 << 1 >> 1)
  ) u_dep_trunc ();
  dep_trunc #(
      .P(~L),
      .W(8'd17)
  ) u_dep_trunc_last ();
  dep_default #(
      .P(~L),
      .N(~L3)
  ) u_dep_default_last ();
  dep_default #(
      .N(~L3),
      .P(~L)
  ) u_dep_default_first ();
  dep_default_width #(.W(32'h123)) u_dep_width ();
  dep_default_width #(
      .W(32'h100),
      .P(~L)
  ) u_dep_width_first ();
  dep_default_width #(
      .P(~L),
      .W(32'h100)
  ) u_dep_width_last ();
  dep_real #(
      .W(16.0),
      .P(X8 << 1 >> 1)
  ) u_dep_real ();
  dep_real #(
      .P(X8 << 1 >> 1),
      .W(16.0)
  ) u_dep_real_last ();
  signed_range #(.P(~L)) u_signed_range ();
  str_dep #(
      .STR({"a", "b"}),
      .P(~L)
  ) u_str_dep ();
  sub #(.P(X8 + X8)) u_add ();
  enum_default #(
      .T(logic [15:0]),
      .P(~L)
  ) u_enum_default ();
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
  sub #(.MD(~L)) u_range_packed ();
  // A type declared in the module, of which the override is a value (IEEE 1800-2023 10.8)
  local_type #(.P(~L)) u_local ();
  // A pattern's default correspondence, which 10.8 does not list, so only built
  // verilator lint_off WIDTHEXPAND
  sub #(.ST('{default: ~L})) u_pattern_default ();
  // verilator lint_on WIDTHEXPAND
  // A defparam, which 10.8 does not list, so only built
  sub u_defparam ();
  defparam u_defparam.P = ~L;

  initial begin
    `checkh(u_dep_width.W, 32'h123);
    `checkh(u_dep_width_first.W, 32'h100);
    `checkh($bits(u_dep_width_first.P), 264);
    `checkh(u_dep_width_first.P[15:0], 16'hffff);
    `checkh($bits(u_dep_width_last.P), 264);
    `checkh(u_dep_width_last.P[15:0], 16'hffff);
    `checkh(u_dep_real.W, 4'h0);
    `checkh(u_dep_real.P, 8'h00);
    `checkh(u_dep_real_last.P, 8'h00);
    `checkh(u_signed_range.P, 17'h1ffff);
    `checkh($bits(u_str_dep.P), 24);
    `checkh(u_str_dep.P, 24'hffffff);
    `checkh(ClsRangeType#(.N(~L3))::n(), 5'd25);
    `checkh(ClsRangeType#(.N(~L3))::bits(), 25);
    `checkh(ClsShare1#(.I(~L3))::bits(), 8);
    `checkh(ClsShare1#(.I(-7))::bits(), 8);
    `checkh(ClsShare2#(.I(-7))::bits(), 8);
    `checkh(ClsShare2#(.I(~L3))::bits(), 8);
    `checkh(cls_share_t::bits(), 8);
    `checkh(ClsShare3#(.I(-7))::bits(), 8);
    `checkh(u_add.P, 16'h0100);
    `checkh(u_enum_default.P, 16'hffff);
    `checkh(u_local.P, 16'hffff);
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
    `checkh(u_packed.MX, 16'hffff);
    `checkh(u_var.P, 16'hfffe);
    `checkh(u_var.I, 4);
    `checkh(Cls#(.P(CFG.b))::get(), 16'h0004);
    `checkh(ClsType#(.I(~L3))::get(), -7);
    `checkh(
    ClsRange#(
    .I(15),
    .P(~L)
    )::get(),
    32'h0000ffff);
    `checkh(u_typedef.TW, 16'hffff);
    `checkh(u_typedef.ST, 24'hffff01);
    `checkh(25'(u_dep_type_last.P), 25'h1ffffff);
    `checkh(25'(u_dep_type_first.P), 25'h1ffffff);
    `checkh($bits(u_dep_bits.P), 25);
    `checkh(25'(u_dep_bits.P), 25'h1ffffff);
    `checkh($bits(u_dep_trunc.P), 8);
    `checkh(u_dep_trunc.P, 8'h00);
    `checkh($bits(u_dep_trunc_last.P), 9);
    `checkh(9'(u_dep_trunc_last.P), 9'h1ff);
    `checkh(u_dep_default_last.W, 25);
    `checkh(25'(u_dep_default_last.P), 25'h1ffffff);
    `checkh(u_dep_default_first.W, 25);
    `checkh(25'(u_dep_default_first.P), 25'h1ffffff);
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
