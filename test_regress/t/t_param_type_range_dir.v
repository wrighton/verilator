// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// A type parameter given a packed type of other bounds than its default, as [0:7] for [7:0], is
// given another type, so names another specialization (IEEE 1800-2023 6.22.1, 8.25), also once
// an instance giving no values has made the default one

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// verilator lint_off ASCRANGE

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
endmodule

module t;
  ifc d ();
  ifc_word dw ();
  ifc_dep dd ();
  ifc_int di ();
  sub s ();

  cls_dep #(8, logic [0:7]) c_asc;
  cls_dep c_dflt;

  initial begin
    virtual ifc vd;
    virtual ifc_dep vdd;
    virtual ifc_int vdi;
    vd = s.same;
    vd = s.same_typedef;
    vdd = s.dep_same;
    vdi = s.int_match;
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
    c_asc = new;
    c_dflt = new;
    `checkd(c_asc.left(), 0);
    `checkd(c_dflt.left(), 7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
