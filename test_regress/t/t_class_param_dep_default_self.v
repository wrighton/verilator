// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A class specialization naming itself by its own parameters, where a default reads another
// parameter, is the specialization the default gives, e.g. a registry of the class

class registry #(
    type T = int
);
  static function T create();
    T t;
    t = new();
    return t;
  endfunction
endclass

// The registry of a component, like uvm_component_registry#(T, Tname)
class named_registry #(
    type T = int,
    string Tname = "<unknown>"
);
  static function T create();
    T t;
    t = new();
    return t;
  endfunction
  static function string type_name();
    return Tname;
  endfunction
endclass

class model #(
    N = 2,
    B = N + 1
);
  typedef registry#(model#(N, B)) type_id;
  typedef named_registry#(model#(N, B), "model") named_id;
  // The unadorned name is the default specialization (IEEE 1800-2023 8.25)
  typedef registry#(model) default_id;
  function int width();
    return int'(B);
  endfunction
  function int width_bits();
    return $bits(B);
  endfunction
endclass

// A default reading a default reading another parameter
class model3 #(
    N = 2,
    B = N + 1,
    C = B * 2
);
  typedef registry#(model3#(N, B, C)) type_id;
  function int width();
    return C;
  endfunction
endclass

// A type default reading a default reading another parameter, as typed, and untyped with a type
// default reading that type; and a type default reading another type default
class model_t #(
    int N = 2,
    int B = N + 1,
    type E = logic [B-1:0]
);
  typedef registry#(model_t#(N, B, E)) type_id;
  function int width();
    return $bits(E);
  endfunction
endclass
class model_tu #(
    N = 2,
    B = N + 1,
    type E = logic [B-1:0],
    type F = E [1:0]
);
  typedef registry#(model_tu#(N, B, E, F)) type_id;
  function int width();
    return $bits(F);
  endfunction
endclass
class model_tt #(
    int N = 2,
    type E = logic [N-1:0],
    type F = E
);
  typedef registry#(model_tt#(N, E, F)) type_id;
  function int width();
    return $bits(F);
  endfunction
endclass

// Circular defaults, not read by a type default, given the parameter starting the cycle
class model_cyc #(
    // verilator lint_off USEBEFOREDECL
    int X = Y,
    // verilator lint_on USEBEFOREDECL
    int Y = X,
    int N = 2,
    type E = logic [N:0]
);
  function int width();
    return $bits(E);
  endfunction
endclass

// A constant default
class model_const #(
    N = 2,
    B = 3
);
  typedef registry#(model_const#(N, B)) type_id;
  function int width();
    return B;
  endfunction
endclass

// A default reading a parameter declared with a type reads its value in that type: an untyped
// parameter takes the type of its default then, or else of its pin (IEEE 1800-2023 6.20.2)
class typed_n #(
    parameter logic [7:0] N = 8'd3,
    parameter B = N
);
  static function int width_bits();
    return $bits(B);
  endfunction
endclass
// The same, specialized in the other order
class typed_n2 #(
    parameter logic [7:0] N = 8'd3,
    parameter B = N
);
  static function int width_bits();
    return $bits(B);
  endfunction
endclass
// A typed default reading a narrower typed parameter, of a pin it truncates
// verilator lint_off WIDTHTRUNC
// verilator lint_off WIDTHEXPAND
class typed_nb #(
    parameter logic [7:0] N = 8'd3,
    parameter logic [15:0] B = N
);
  static function int value();
    return int'(B);
  endfunction
endclass
// verilator lint_on WIDTHEXPAND
// verilator lint_on WIDTHTRUNC

// An untyped parameter overridden takes the type of the pin, wider or narrower than its
// default's, signed, a string or real; one declared with a type keeps it (IEEE 1800-2023 6.20.2)
// verilator lint_off WIDTHEXPAND
class untyped_pin #(
    parameter logic [7:0] N = 8'd3,
    parameter B = N,
    parameter int T = 5
);
  static function int width_bits();
    return $bits(B);
  endfunction
  static function bit is_negative();
    return B < 0;
  endfunction
  static function int typed_bits();
    return $bits(T);
  endfunction
endclass
class untyped_kind #(
    parameter logic [7:0] N = 8'd3,
    parameter B = N
);
  static function string type_name();
    return $typename(B);
  endfunction
endclass

// An untyped default reading a typed default reading a typed parameter, of a pin it truncates,
// specialized with and without a pin of the untyped one, in either order
// verilator lint_off WIDTHTRUNC
class chain3 #(
    parameter logic [7:0] N = 2,
    parameter int B = N + 1,
    parameter C = B
);
  static function int value();
    return C;
  endfunction
endclass
class chain3b #(
    parameter logic [7:0] N = 2,
    parameter int B = N + 1,
    parameter C = B
);
  static function int value();
    return C;
  endfunction
endclass
module chain3_mod #(
    parameter logic [7:0] N = 2,
    parameter int B = N + 1,
    parameter C = B
) ();
endmodule
// verilator lint_on WIDTHTRUNC

// An interface type default reading a default reading another parameter, or another type
// default, of instances giving a type the value of that default, and another
interface tifc #(
    parameter int N = 2,
    parameter int B = N + 1,
    parameter type E = logic [B-1:0],
    parameter type F = E
);
  F f;
endinterface

// The same, below one giving no values
module tifc_sub;
  tifc #(.N(4)) ti_dflt ();
  tifc #(.N(4), .E(logic [4:0])) ti_e ();
  tifc #(.N(4), .F(logic [4:0])) ti_f ();
endmodule

module typed_mod #(
    parameter logic [7:0] N = 8'd3,
    parameter B = N,
    parameter int T = 5
) ();
  localparam int BW = $bits(B);
  localparam bit BS = B < 0;
  localparam int TW = $bits(T);
endmodule
// verilator lint_on WIDTHEXPAND

// A type default reading a type parameter of the enclosing module
module outer_mod #(
    parameter type T = int
);
  class inner #(
      int N = 1,
      type U = T
  );
    static function int b();
      return $bits(U) * 10 + N;
    endfunction
  endclass
  function int r();
    return inner#(3, byte)::b() * 1000 + inner#(2)::b();
  endfunction
endmodule

module t;
  tifc ti_d ();
  tifc_sub ts ();
  tifc #(.N(4)) ti_dflt ();
  tifc #(.N(4), .E(logic [4:0])) ti_e ();
  tifc #(.N(4), .F(logic [4:0])) ti_f ();
  tifc #(.N(4), .E(logic [2:0])) ti_other ();
  chain3_mod #(.N(300)) c3_dflt ();
  chain3_mod #(.N(300), .C(301)) c3_pin ();
  chain3_mod #(.N(300), .C(301)) c3b_pin ();
  chain3_mod #(.N(300)) c3b_dflt ();
  typed_mod #(4) tm_dflt ();
  typed_mod #(4, 4) tm_pin ();
  typed_mod #(4, 16'd5) tm_wide ();
  typed_mod #(4, 4'd5) tm_narrow ();
  typed_mod #(4, -1) tm_neg ();
  typed_mod #(4, 8'sd5) tm_signed ();
  typed_mod #(4, 4, 16'd2) tm_typed ();
  model #(4) a;
  model #(4, 5) a_explicit;
  model #(4) a_named;
  model #(5) b;
  model #(4, 7) c;
  model #() d;
  model #(4, 5'd5) e;
  model3 #(4) f;
  model_const #(4) g;
  model_t mt_d;
  model_t #(2, 3) mt_e;
  model_t #(4) mt_a;
  model_t #(4, 6) mt_c;
  model_tu mtu_d;
  model_tu #(4) mtu_a;
  model_tt mtt_d;
  model_tt #(4) mtt_a;
  model_cyc #(.X(1)) mcyc;
  outer_mod om ();
  outer_mod #(.T(shortint)) om_s ();

  initial begin
    virtual tifc #(.N(4)) vti;
    vti = ti_dflt;
    vti = ti_e;
    vti = ti_f;
    `checkd($bits(vti.f), 5);
    `checkd($bits(ti_other.f), 3);
    `checkd($bits(ti_d.f), 3);
    vti = ts.ti_dflt;
    vti = ts.ti_e;
    vti = ts.ti_f;
    `checkd($bits(vti.f), 5);
    a = model#(4)::type_id::create();
    `checkd(a.width(), 5);
    // The same specialization written with all its parameters
    a_explicit = model#(4)::type_id::create();
    `checkd(a_explicit.width(), 5);
    a = model#(4, 5)::type_id::create();
    `checkd(a.width(), 5);
    a_named = model#(4)::named_id::create();
    `checkd(a_named.width(), 5);
    if (model#(4)::named_id::type_name() != "model") `stop;
    // Other specializations stay apart
    b = model#(5)::type_id::create();
    `checkd(b.width(), 6);
    c = model#(4, 7)::type_id::create();
    `checkd(c.width(), 7);
    d = model#(4)::default_id::create();
    `checkd(d.width(), 3);
    // An untyped parameter is of the type of its value (IEEE 1800-2023 6.20.2)
    e = model#(4, 5'd5)::type_id::create();
    `checkd(e.width(), 5);
    `checkd(e.width_bits(), 5);
    `checkd(a.width_bits(), 32);
    f = model3#(4)::type_id::create();
    `checkd(f.width(), 10);
    g = model_const#(4)::type_id::create();
    `checkd(g.width(), 3);
    mt_d = model_t#()::type_id::create();
    `checkd(mt_d.width(), 3);
    mt_e = mt_d;
    mt_a = model_t#(4)::type_id::create();
    `checkd(mt_a.width(), 5);
    mt_c = model_t#(4, 6)::type_id::create();
    `checkd(mt_c.width(), 6);
    mtu_d = model_tu#()::type_id::create();
    `checkd(mtu_d.width(), 6);
    mtu_a = model_tu#(4)::type_id::create();
    `checkd(mtu_a.width(), 10);
    mtt_d = model_tt#()::type_id::create();
    `checkd(mtt_d.width(), 2);
    mtt_a = model_tt#(4)::type_id::create();
    `checkd(mtt_a.width(), 4);
    mcyc = new;
    `checkd(mcyc.width(), 3);
    `checkd(typed_n#(4)::width_bits(), 8);
    `checkd(typed_n#(4, 4)::width_bits(), 32);
    `checkd(typed_n2#(4, 4)::width_bits(), 32);
    `checkd(typed_n2#(4)::width_bits(), 8);
    `checkd(typed_nb#(300)::value(), 44);
    `checkd(typed_nb#(300, 300)::value(), 300);
    `checkd(typed_nb#(44, 44)::value(), 44);
    `checkd(chain3#(.N(300))::value(), 45);
    `checkd(chain3#(.N(300), .C(301))::value(), 301);
    `checkd(chain3b#(.N(300), .C(301))::value(), 301);
    `checkd(chain3b#(.N(300))::value(), 45);
    `checkd(c3_dflt.C, 45);
    `checkd(c3_pin.C, 301);
    `checkd(c3b_pin.C, 301);
    `checkd(c3b_dflt.C, 45);
    `checkd(tm_dflt.BW, 8);
    `checkd(tm_pin.BW, 32);
    `checkd(tm_wide.BW, 16);
    `checkd(tm_narrow.BW, 4);
    `checkd(tm_neg.BW, 32);
    `checkd(tm_neg.BS, 1'b1);
    `checkd(tm_signed.BW, 8);
    `checkd(tm_signed.BS, 1'b0);
    `checkd(tm_typed.TW, 32);
    `checkd(untyped_pin#(4)::width_bits(), 8);
    `checkd(untyped_pin#(4, 4)::width_bits(), 32);
    `checkd(untyped_pin#(4, 16'd5)::width_bits(), 16);
    `checkd(untyped_pin#(4, 4'd5)::width_bits(), 4);
    `checkd(untyped_pin#(4, -1)::width_bits(), 32);
    `checkd(untyped_pin#(4, -1)::is_negative(), 1'b1);
    `checkd(untyped_pin#(4, 4, 16'd2)::typed_bits(), 32);
    if (untyped_kind#(4, "ab")::type_name() != "bit[15:0]") `stop;
    if (untyped_kind#(4, 1.5)::type_name() != "real") `stop;
    `checkd(om.r(), 83322);
    `checkd(om_s.r(), 83162);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
