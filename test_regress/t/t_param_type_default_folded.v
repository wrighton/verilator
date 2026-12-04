// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A type parameter whose default names a declaration of its module, given a type and another
// parameter, names another specialization than an instance giving only the other parameter,
// also once a parameter reading it is elaborated in the template (IEEE 1800-2023 6.20.2,
// 6.20.3, 25.9)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A default naming a type declared in the interface, read by another parameter
interface ifc_decl;
  parameter int A = 1;
  typedef logic [A-1:0] a_t;
  parameter type T = a_t;
  parameter int L = $bits(T);
  T v;
endinterface

// Likewise through a parameter whose default reads another
interface ifc_chain;
  parameter int B = 2;
  parameter int A = B - 1;
  typedef logic [A-1:0] a_t;
  parameter type T = a_t;
  parameter int L = $bits(T);
  T v;
endinterface

// A default reading a value parameter
interface ifc_value #(
    parameter int A = 1,
    parameter type T = logic [A-1:0],
    parameter int L = $bits(T)
);
  T v;
endinterface

class cls_value #(
    int A = 1,
    type T = logic [A-1:0],
    int L = $bits(T)
);
  static int count = 0;
  function new();
    ++count;
  endfunction
endclass

module sub;
  ifc_decl #(.A(5), .T(logic [0:0])) decl_one ();
  ifc_decl #(.A(1), .T(logic [0:0])) decl_dflt ();
  ifc_chain #(.B(6), .T(logic [0:0])) chain_one ();
  ifc_chain #(.A(1), .T(logic [0:0])) chain_dflt ();
  ifc_value #(.A(5), .T(logic [0:0])) value_one ();
  ifc_value #(.A(1), .T(logic [0:0])) value_dflt ();
endmodule

module t;
  ifc_decl dd ();
  ifc_decl #(.A(5)) d5 ();
  ifc_chain dc ();
  ifc_chain #(.B(6)) c6 ();
  ifc_value dv ();
  ifc_value #(.A(5)) v5 ();
  sub s ();

  initial begin
    virtual ifc_decl vdecl;
    virtual ifc_chain vchain;
    virtual ifc_value vvalue;
    cls_value #() c_dflt;
    cls_value #(5, logic [0:0]) c_one;
    cls_value #(1, logic [0:0]) c_dflt_too;
    vdecl = dd;
    vdecl = s.decl_dflt;
    vchain = dc;
    vchain = s.chain_dflt;
    vvalue = dv;
    vvalue = s.value_dflt;
    c_dflt = new;
    c_one = new;
    c_dflt_too = new;
    `checkd($bits(dd.v), 1);
    `checkd($bits(d5.v), 5);
    `checkd(d5.L, 5);
    `checkd($bits(s.decl_one.v), 1);
    `checkd(s.decl_one.L, 1);
    `checkd($bits(dc.v), 1);
    `checkd($bits(c6.v), 5);
    `checkd($bits(s.chain_one.v), 1);
    `checkd(s.chain_one.L, 1);
    `checkd($bits(dv.v), 1);
    `checkd($bits(v5.v), 5);
    `checkd($bits(s.value_one.v), 1);
    `checkd(s.value_one.L, 1);
    `checkd(c_one.L, 1);
    `checkd(c_one.count, 1);
    `checkd(c_dflt.count, 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
