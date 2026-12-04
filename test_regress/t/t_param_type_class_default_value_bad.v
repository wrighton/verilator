// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A type parameter defaulting to a parameterized class, given a specialization giving a type to
// a value parameter of the class (IEEE 1800-2023 6.20.2)

class P #(
    int N = 1
);
endclass

interface ifc #(
    parameter type T = P#(1)
);
  T v;
endinterface

module t;
  // Bad: int is not a value
  ifc #(.T(P#(int))) bad ();
endmodule
