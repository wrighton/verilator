// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A type query in a parameter value of an instance, of a member of a parameterized interface
// instance below a module instance, which is specialized with that module, still to come

interface bus #(
    parameter int W = 4
) ();
  logic [W-1:0] d;
endinterface

module sub;
  bus #(.W(9)) b9 ();
endmodule

module sizer #(
    parameter int W = 1
) ();
  logic [W-1:0] v;
endmodule

module t;
  sub s ();
  sizer #(.W($bits(s.b9.d))) sz ();
endmodule
