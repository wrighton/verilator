// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A virtual interface type includes the default or given values of the interface's parameters
// (IEEE 1800-2023 25.9), also as a type parameter value passed on to another class or module,
// and when no interface instance has those values

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface ifc #(
    parameter int W = 7
);
  logic [W-1:0] data;
  modport mp(input data);
endinterface

interface sifc #(
    parameter int W = 3
);
  logic [W-1:0] data;
endinterface

interface nifc #(
    parameter int W = 5
);
  logic [W-1:0] data;
endinterface

interface difc #(
    parameter int W = 31
);
  logic [W-1:0] data;
endinterface

interface lifc #(
    parameter int W = 13
);
  logic [W-1:0] data;
endinterface

typedef virtual ifc vif_arr_t[3:1];
typedef virtual ifc vif_q_t[$];
typedef virtual ifc vif_dyn_t[];
typedef virtual ifc vif_assoc_t[int];
typedef struct {
  int k;
  virtual sifc v;
} vif_s_t;
typedef struct {
  int a;
  struct {
    virtual nifc v;
    int b;
  } in;
} vif_nest_t;
typedef struct {struct {struct {virtual difc v;} i2;} i1;} vif_deep_t;

class Res #(
    type T = int
);
  T v;
  static function string name();
    return $typename(T);
  endfunction
endclass

// Passes its type parameter on to Res
class Db #(
    type T = int
);
  typedef Res#(T) res_t;
  Res #(T) r;
  function new();
    r = new;
  endfunction
  static function string name();
    return Res#(T)::name();
  endfunction
  static function string typedefName();
    return res_t::name();
  endfunction
endclass

// Passes its type parameter on to Res
module sub #(
    type T = int
);
  initial `checks(Res#(T)::name(), "virtual interface ifc#(7)");
endmodule

module t;
  // Instances have none of the parameter values below but 15
  ifc #(15) i15 ();
  sifc #(4) s4 ();
  nifc #(6) n6 ();
  difc #(32) d32 ();
  lifc #(14) l14 ();

  sub #(.T(virtual ifc)) u_sub ();

  // Only a parameter value refers to this array type
  typedef virtual ifc #(9) vif_pair_t[2];
  localparam int NPAIR = $size(vif_pair_t);
  vif_pair_t pair;

  // Only a parameter of this structure type refers to its interface
  typedef struct {
    int k;
    virtual lifc v;
  } lp_s_t;
  localparam lp_s_t LP = '{k: 3, v: null};

  initial begin
    Db #(virtual ifc) d7;
    Db #(virtual ifc #(33)) d33;
    Db #(virtual ifc #(15)) d15;
    Db #(vif_s_t) ds;
    Db #(struct {virtual ifc #(5) v;}) da;
    Db #(vif_arr_t) darr;
    Db #(vif_nest_t) dn;
    Db #(vif_deep_t) dd;
    d7 = new;
    d33 = new;
    d15 = new;
    ds = new;
    da = new;
    darr = new;
    dn = new;
    dd = new;

    `checks(Db#(virtual ifc)::name(), "virtual interface ifc#(7)");
    `checks(Db#(virtual ifc)::typedefName(), "virtual interface ifc#(7)");
    `checks(Db#(virtual ifc #(33))::name(), "virtual interface ifc#(33)");
    `checks(Db#(virtual ifc #(15))::name(), "virtual interface ifc#(15)");
    `checks(Db#(virtual ifc.mp)::name(), "virtual interface ifc#(7).mp");
    `checks(Res#(vif_arr_t)::name(), "virtual interface ifc#(7)$[3:1]");
    `checks(Db#(vif_arr_t)::name(), "virtual interface ifc#(7)$[3:1]");
    `checks(Db#(vif_q_t)::name(), "virtual interface ifc#(7)$[$]");
    `checks(Db#(vif_dyn_t)::name(), "virtual interface ifc#(7)$[]");
    `checks(Db#(vif_assoc_t)::name(), "virtual interface ifc#(7)$[int]");

    `checkd($bits(d7.r.v.data), 7);
    `checkd($bits(d33.r.v.data), 33);
    `checkd($bits(ds.r.v.v.data), 3);
    `checkd($bits(da.r.v.v.data), 5);
    `checkd($bits(dn.r.v.in.v.data), 5);
    `checkd($bits(dd.r.v.i1.i2.v.data), 31);
    `checkd($size(darr.r.v), 3);
    `checkd(NPAIR, 2);
    `checkd(LP.k, 3);
    `checkd($bits(LP.v.data), 13);
    `checks($typename(pair), "virtual interface ifc#(9)$[0:1]");

    d15.r.v = i15;
    i15.data = 15'h1234;
    `checkd(d15.r.v.data, 15'h1234);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
