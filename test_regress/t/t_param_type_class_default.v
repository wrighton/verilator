// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A type parameter whose default is a parameterized class, given another specialization of the
// class, names another specialization, and given the default's, however written, names the
// default one (IEEE 1800-2023 8.25, 25.9)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class P #(
    int N = 1
);
  function int n();
    return N;
  endfunction
endclass

interface ifc #(
    parameter type T = P#(1)
);
  T v;
endinterface

// A default giving no values
interface ifc_dflt #(
    parameter type T = P#()
);
  T v;
endinterface

// A default reading another parameter
interface ifc_dep #(
    parameter int N = 1,
    parameter type T = P#(N)
);
  T v;
endinterface

// No instance giving no values
interface ifc_none #(
    parameter type T = P#(1)
);
  T v;
endinterface

// A module, whose class values are deparameterized before they are compared
module m #(
    parameter type T = P#(1)
);
  function automatic int n();
    T h = new;
    return h.n();
  endfunction
endmodule

module sub;
  ifc #(.T(P#(2))) two ();
  ifc #(.T(P#(1))) one ();
  ifc #(.T(P#())) dflt ();
  ifc #(.T(P#(.N(1)))) named ();
  ifc_dflt #(.T(P#(3))) three ();
  ifc_dep #(.T(P#(4))) four ();
  ifc_none #(.T(P#(5))) five ();
endmodule

module t;
  ifc d ();
  ifc_dflt dd ();
  ifc_dep ddep ();
  sub s ();
  m m0 ();
  m #(.T(P#(1))) m1 ();
  m #(.T(P#(2))) m2 ();
  m #(.T(P#(1))) m1_again ();
  m #(.T(P#())) m1_dflt ();

  initial begin
    virtual ifc vd;
    vd = s.one;
    vd = s.dflt;
    vd = s.named;
    s.two.v = new;
    s.three.v = new;
    s.four.v = new;
    s.five.v = new;
    vd.v = new;
    `checkd(s.two.v.n(), 2);
    `checkd(s.three.v.n(), 3);
    `checkd(s.four.v.n(), 4);
    `checkd(s.five.v.n(), 5);
    `checkd(vd.v.n(), 1);
    `checkd(m0.n(), 1);
    `checkd(m1.n(), 1);
    `checkd(m2.n(), 2);
    `checkd(m1_again.n(), 1);
    `checkd(m1_dflt.n(), 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
