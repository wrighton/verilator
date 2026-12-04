// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Type parameters of two classes whose defaults name each other

typedef class Y;

class X #(
    type T = Y#()::T2
);
  static T v;
endclass

class Y #(
    type T2 = X#()::T
);
  static T2 v;
endclass

module t;
  initial begin
    X#()::v = 0;
  end
endmodule
