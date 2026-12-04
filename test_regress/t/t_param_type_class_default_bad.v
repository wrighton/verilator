// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An instance given another specialization of the default's class is not of the type of a
// virtual interface relying on the default (IEEE 1800-2023 25.9)

class P #(
    int N = 1
);
endclass

interface ifc #(
    parameter type T = P#(1)
);
  T v;
endinterface

module sub;
  ifc #(.T(P#(2))) two ();
endmodule

module t;
  ifc d ();
  sub s ();

  initial begin
    virtual ifc vd;
    // Bad: P#(2) is not P#(1)
    vd = s.two;
  end
endmodule
