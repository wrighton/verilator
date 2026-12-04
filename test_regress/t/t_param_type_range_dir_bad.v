// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An instance given a type of other bounds than the default is not of the type of a virtual
// interface relying on the default (IEEE 1800-2023 25.9)

// verilator lint_off ASCRANGE

interface ifc #(
    parameter type T = logic [7:0],
    parameter int L = $bits(T)
);
  T v;
endinterface

module sub;
  ifc #(.T(logic [0:7])) asc ();
endmodule

module t;
  ifc d ();
  sub s ();

  initial begin
    virtual ifc vd;
    // Bad: logic [0:7] is not logic [7:0]
    vd = s.asc;
  end
endmodule
