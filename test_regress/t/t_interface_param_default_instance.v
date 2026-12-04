// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A reference giving no parameter values, before or after others, does not change which values
// the others name a specialization with: one giving a parameter the value its default computes
// from the others' values is the specialization of one leaving it to its default, and one giving
// another value is another (IEEE 1800-2023 8.25, 23.10, 25.9)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

package pkg;
  function automatic int triple(int v);
    return v * 3;
  endfunction
endpackage

interface ifc #(
    parameter A = 8,
    parameter B = A
);
  logic [B-1:0] b;
endinterface

interface ifc_int #(
    parameter int A = 8,
    parameter int B = A
);
  logic [B-1:0] b;
endinterface

// A default reading another parameter given no value
interface ifc_chain #(
    parameter A = 8,
    parameter C = A,
    parameter B = C
);
  logic [B-1:0] b;
endinterface

interface ifc_chain_int #(
    parameter int A = 8,
    parameter int C = A,
    parameter int B = C
);
  logic [B-1:0] b;
endinterface

interface ifc_local #(
    parameter int A = 8,
    localparam int L = A + 1,
    parameter int B = L
);
  logic [B-1:0] b;
endinterface

interface ifc_expr #(
    parameter int A = 8,
    parameter int B = A + 1
);
  logic [B-1:0] b;
endinterface

interface ifc_func #(
    parameter int A = 8,
    parameter int B = pkg::triple(A)
);
  logic [B-1:0] b;
endinterface

interface ifc_real #(
    parameter real R = 1.5,
    parameter real R2 = R * 2
);
  logic [$rtoi(R2*10)-1:0] b;
endinterface

// A default reading a type parameter, directly or through a type
interface ifc_type #(
    parameter type T = logic [7:0],
    parameter int W = $bits(T)
);
  logic [W-1:0] b;
endinterface

interface ifc_tdep #(
    parameter int A = 8,
    parameter type T = logic [A-1:0],
    parameter int W = $bits(T)
);
  logic [W-1:0] b;
endinterface

interface ifc_tdef;
  parameter int A = 8;
  typedef logic [A-1:0] a_t;
  parameter int W = $bits(a_t);
  logic [W-1:0] b;
endinterface

// A parameter whose type reads another
interface ifc_ptype #(
    parameter int W = 8,
    parameter logic [W-1:0] P = '1
);
  function automatic int pv();
    return int'(P);
  endfunction
endinterface

// verilator lint_off WIDTHTRUNC
interface ifc_tval #(
    parameter int A = 8,
    parameter logic [A-1:0] B = A - 1
);
  // verilator lint_on WIDTHTRUNC
  function automatic int bv();
    return int'(B) * 100 + $bits(B);
  endfunction
endinterface

// One giving no values whose type is queried
interface ifc_query #(
    parameter int A = 8,
    parameter int B = A
);
  logic [B-1:0] b;
endinterface

module user #(
    parameter int W = 1
) (
    output int o
);
  assign o = W;
endmodule

// Ones giving no values deeper than the others
interface ifc_late #(
    parameter A = 8,
    parameter B = A
);
  logic [B-1:0] b;
endinterface

module sub_late;
  ifc_late d ();
endmodule

// A class naming itself with its parameters, as a factory registration does
class registry #(
    type T = int
);
  static int cnt;
endclass

class model #(
    N = 2,
    B = N + 1
);
  typedef registry#(model#(N, B)) type_id;
  typedef registry#(model) default_id;
endclass

// Ones giving values, deeper than the ones giving none
module sub;
  ifc #(.A(9), .B(8)) x ();
  ifc #(.A(9)) y ();
  ifc #(.B(8)) eb ();
  ifc #(.A(8), .B(8)) eab ();
  ifc_int #(.A(9), .B(8)) xi ();
  ifc_int #(.A(9)) yi ();
  ifc_chain #(.A(9), .B(8)) cx ();
  ifc_chain #(.A(9)) cy ();
  ifc_chain_int #(.A(9), .B(8)) cxi ();
  ifc_chain_int #(.A(9)) cyi ();
  ifc_local #(.A(9), .B(9)) lcx ();
  ifc_local #(.A(9)) lcy ();
  ifc_expr #(.A(9), .B(9)) ex ();
  ifc_expr #(.A(9)) ey ();
  ifc_func #(.A(9), .B(24)) fx ();
  ifc_func #(.A(9)) fy ();
  ifc_func #(.B(24)) fz ();
  ifc_real #(.R2(3.0)) rz ();
  ifc_type #(.T(logic [8:0]), .W(8)) tx ();
  ifc_type #(.T(logic [8:0])) ty ();
  ifc_tdef #(.A(9), .W(8)) tdx ();
  ifc_tdef #(.A(9)) tdy ();
  ifc_tdep #(.A(9), .W(8)) dx ();
  ifc_tdep #(.A(9)) dy ();
  ifc_ptype #(.W(9), .P(255)) px ();
  ifc_ptype #(.W(9)) py ();
  ifc_ptype #(.W(9), .P(511)) pz ();
  ifc_tval #(.A(9), .B(7)) vx ();
  ifc_tval #(.A(9)) vy ();
  ifc_tval #(.A(9), .B(8)) vz ();
  ifc_query #(.A(9), .B(8)) qx ();
  ifc_query #(.A(9)) qy ();
endmodule

module t;
  ifc d ();
  ifc_int di ();
  ifc_chain dc ();
  ifc_chain_int dci ();
  ifc_local dl ();
  ifc_expr de ();
  ifc_func df ();
  ifc_real dr ();
  ifc_type dt ();
  ifc_tdef dtd ();
  ifc_tdep dd ();
  ifc_ptype dp ();
  ifc_tval dv ();
  ifc_query dq ();
  int qo;
  user #(.W($bits(dq.b))) u (qo);
  // Not checked: one giving no values whose type a declaration here queries, as
  // 'localparam int W = $bits(dq.b)', as that query elaborates the template before
  // others are, which needs the template kept before resolving it (#5645)
  sub s ();
  ifc_late #(.A(9), .B(8)) lx ();
  ifc_late #(.A(9)) ly ();
  sub_late sl ();

  initial begin
    virtual ifc vd;
    virtual ifc_func vfz;
    virtual ifc_real vrz;
    model md;
    vd = s.eb;
    `checkd($bits(vd.b), 8);
    vd = s.eab;
    `checkd($bits(vd.b), 8);
    vfz = s.fz;
    vrz = s.rz;
    `checkd($bits(vfz.b), 24);
    `checkd($bits(vrz.b), 30);

    `checkd($bits(s.x.b), 8);
    `checkd($bits(s.y.b), 9);
    `checkd($bits(s.xi.b), 8);
    `checkd($bits(s.yi.b), 9);
    `checkd($bits(s.cx.b), 8);
    `checkd($bits(s.cy.b), 9);
    `checkd($bits(s.cxi.b), 8);
    `checkd($bits(s.cyi.b), 9);
    `checkd($bits(s.lcx.b), 9);
    `checkd($bits(s.lcy.b), 10);
    `checkd($bits(s.ex.b), 9);
    `checkd($bits(s.ey.b), 10);
    `checkd($bits(s.fx.b), 24);
    `checkd($bits(s.fy.b), 27);
    `checkd($bits(s.tdx.b), 8);
    `checkd($bits(s.tdy.b), 9);
    `checkd($bits(s.tx.b), 8);
    `checkd($bits(s.ty.b), 9);
    `checkd($bits(s.dx.b), 8);
    `checkd($bits(s.dy.b), 9);
    `checkd(s.px.pv(), 255);
    `checkd(s.py.pv(), 511);
    `checkd(s.pz.pv(), 511);
    `checkd(s.vx.bv(), 709);
    `checkd(s.vy.bv(), 809);
    `checkd(dv.bv(), 708);
    `checkd($bits(s.qx.b), 8);
    `checkd($bits(s.qy.b), 9);
    `checkd(u.W, 8);
    `checkd($bits(lx.b), 8);
    `checkd($bits(ly.b), 9);
    `checkd($bits(sl.d.b), 8);
    `checkd($bits(d.b), 8);
    `checkd($bits(de.b), 9);
    `checkd(dp.pv(), 255);

    md = new;
    model#()::type_id::cnt = 5;
    `checkd(model#()::default_id::cnt, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
