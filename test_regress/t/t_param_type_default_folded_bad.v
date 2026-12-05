// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An instance given a type and another parameter is not of the type of a virtual interface
// relying on the default of the type, even once a parameter reading it is elaborated in the
// template (IEEE 1800-2023 25.9)

interface ifc;
  parameter int A = 1;
  typedef logic [A-1:0] a_t;
  parameter type T = a_t;
  parameter int L = $bits(T);
  T v;
endinterface

module sub;
  ifc #(.A(5), .T(logic [0:0])) one ();
endmodule

module t;
  ifc d ();
  ifc #(.A(5)) d5 ();
  sub s ();

  initial begin
    virtual ifc #(.A(5)) v5;
    v5 = d5;
    // Bad: logic [0:0] is not the default logic [4:0]
    v5 = s.one;
  end
endmodule
