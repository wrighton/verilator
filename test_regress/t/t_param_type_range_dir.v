// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A type parameter given a packed type of other bounds than its default, as [0:7] for [7:0], is
// given another type, so names another specialization (IEEE 1800-2023 6.22.1, 8.25), also once
// an instance giving no values has made the default one

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// verilator lint_off ASCRANGE

package pkg_rd;
  typedef int int_t;
  localparam type int_lt = int;
endpackage

typedef logic [7:0] byte_t;
typedef logic [3:0][7:0] word_t;
typedef logic [0:3][7:0] word_asc_t;

interface ifc #(
    parameter type T = logic [7:0],
    parameter int L = $bits(T)
);
  T v;
endinterface

interface ifc_word #(
    parameter type T = word_t,
    parameter int L = $bits(T)
);
  T v;
endinterface

// A type given that matches the default without being written the same names the default
// specialization (IEEE 1800-2023 6.22.1 e), 8.25)
interface ifc_int #(
    parameter type T = int,
    parameter int L = $bits(T)
);
  T v;
endinterface

// A type default reading another parameter
interface ifc_dep #(
    parameter int W = 8,
    parameter type T = logic [W-1:0],
    parameter int L = $bits(T)
);
  T v;
endinterface

// A type default naming a type declared in the interface, reading another parameter, is the
// type it names with an instance's value of that parameter
interface ifc_decl;
  parameter int A = 1;
  typedef logic [A-1:0] a_t;
  parameter type T = a_t;
  T v;
endinterface

// Likewise a type declared in the interface reading another type parameter
interface ifc_tdecl;
  parameter type E = int;
  typedef E e_t;
  parameter type T = e_t;
  T v;
endinterface

// A type default naming another type parameter is the type an instance gives that one
interface ifc_tpar #(
    parameter type T = int,
    parameter type U = T
);
  U v;
endinterface

// A type default reading a value parameter is the type with an instance's value of it
interface ifc_vdep #(
    parameter int A = 1,
    parameter type T = logic [A-1:0]
);
  T v;
endinterface

// Likewise through a local parameter
interface ifc_lvdep #(
    parameter int A = 1,
    localparam int W = 2 * A,
    parameter type T = logic [W-1:0]
);
  T v;
endinterface

// A type default naming a type declared elsewhere, given a matching type and another
// parameter, names the specialization the default does
interface ifc_pkg #(
    parameter int A = 1,
    parameter type T = pkg_rd::int_t
);
  T v;
endinterface

// Likewise a type parameter declared in a package
interface ifc_pkgpar #(
    parameter int A = 1,
    parameter type T = pkg_rd::int_lt
);
  T v;
endinterface

class cls_pkg #(
    int A = 1,
    type T = pkg_rd::int_t
);
  static int count = 0;
  function new();
    ++count;
  endfunction
endclass

class cls_val #(
    int A = 1
);
  static function int n();
    return A;
  endfunction
endclass

// A type default naming a class specialized by a value parameter
interface ifc_cdep #(
    parameter int A = 1,
    parameter type T = cls_val#(A)
);
  function int n();
    return T::n();
  endfunction
endinterface

class cls_dep #(
    int W = 8,
    type T = logic [W-1:0]
);
  T v;
  function int left();
    return $left(v);
  endfunction
endclass

module sub;
  ifc #(.T(logic [0:7])) asc ();
  ifc #(.T(logic [8:1])) offset ();
  ifc #(.T(logic [7:0])) same ();
  ifc #(.T(byte_t)) same_typedef ();
  ifc_word #(.T(word_asc_t)) word_asc ();
  ifc_dep #(.T(logic [0:7])) dep_asc ();
  ifc_dep #(.T(logic [7:0])) dep_same ();
  ifc_int #(.T(bit signed [31:0])) int_match ();
  ifc_decl #(.A(5), .T(logic [0:0])) decl_one ();
  ifc_decl #(.A(5), .T(logic)) decl_bit ();
  ifc_decl #(.A(1), .T(logic [0:0])) decl_dflt ();
  ifc_tdecl #(.E(byte), .T(int)) tdecl_int ();
  ifc_tdecl #(.E(int), .T(int)) tdecl_dflt ();
  ifc_tpar #(byte, bit signed [31:0]) tpar_int ();
  ifc_vdep #(.A(5), .T(logic [0:0])) vdep_one ();
  ifc_lvdep #(.A(5), .T(logic [1:0])) lvdep_two ();
  ifc_pkg #(.A(5), .T(bit signed [31:0])) pkg_int ();
  ifc_pkgpar #(.A(5), .T(bit signed [31:0])) pkgpar_int ();
  ifc_cdep #(.A(5), .T(cls_val#(1))) cdep_one ();
endmodule

module t;
  ifc d ();
  ifc_word dw ();
  ifc_dep dd ();
  ifc_int di ();
  ifc_decl #(.A(5)) dl ();
  ifc_tpar #(byte) dt ();
  ifc_tdecl #(.E(byte)) dtd ();
  ifc_vdep #(.A(5)) dv ();
  ifc_lvdep #(.A(5)) dlv ();
  ifc_cdep #(.A(5)) dc ();
  sub s ();

  cls_dep #(8, logic [0:7]) c_asc;
  cls_dep c_dflt;

  initial begin
    virtual ifc vd;
    virtual ifc_dep vdd;
    virtual ifc_int vdi;
    virtual ifc_decl vdecl;
    virtual ifc_tdecl vtdecl;
    virtual ifc_pkg #(.A(5)) vpkg;
    virtual ifc_pkgpar #(.A(5)) vpkgpar;
    cls_pkg #(5, bit signed [31:0]) cp_int;
    cls_pkg #(5) cp_dflt;
    vd = s.same;
    vd = s.same_typedef;
    vdd = s.dep_same;
    vdi = s.int_match;
    vdecl = s.decl_dflt;
    vtdecl = s.tdecl_dflt;
    vpkg = s.pkg_int;
    vpkgpar = s.pkgpar_int;
    `checkd($left(d.v), 7);
    `checkd($left(s.asc.v), 0);
    `checkd($right(s.asc.v), 7);
    `checkd($left(s.offset.v), 8);
    `checkd($right(s.offset.v), 1);
    `checkd($left(s.same.v), 7);
    `checkd($left(dw.v), 3);
    `checkd($left(s.word_asc.v), 0);
    `checkd($left(dd.v), 7);
    `checkd($left(s.dep_asc.v), 0);
    `checkd($left(s.dep_same.v), 7);
    `checkd($bits(vdi.v), 32);
    `checkd($bits(dl.v), 5);
    `checkd($bits(s.decl_one.v), 1);
    `checkd($bits(s.decl_bit.v), 1);
    `checkd($bits(dtd.v), 8);
    `checkd($bits(s.tdecl_int.v), 32);
    `checkd($bits(dt.v), 8);
    `checkd($bits(s.tpar_int.v), 32);
    `checkd($bits(dv.v), 5);
    `checkd($bits(s.vdep_one.v), 1);
    `checkd($bits(dlv.v), 10);
    `checkd($bits(s.lvdep_two.v), 2);
    `checkd(dc.n(), 5);
    `checkd(s.cdep_one.n(), 1);
    cp_int = new;
    cp_dflt = new;
    `checkd(cp_dflt.count, 2);
    c_asc = new;
    c_dflt = new;
    `checkd(c_asc.left(), 0);
    `checkd(c_dflt.left(), 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
