// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

class Val #(
    int P = 0
);
  int p = P;
endclass

class C #(
    int N = 3
);
  class Inner;
    localparam int LP = N * 2;
  endclass
endclass

// A parameter of a class nested in a specialization, through a chain of scopes
class D #(
    int N = 3
) extends Val #(C #(N)::Inner::LP);
endclass

module t;
  D #(6) d = new;
endmodule
