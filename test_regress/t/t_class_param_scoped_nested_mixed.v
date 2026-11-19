// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Scope references through specializations, with an unsupported one ignored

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
    int x = LP;
  endclass
endclass

class D #(
    int N = 3
) extends Val #(C #(N)::Inner::LP);
endclass

module t;
  D #(6) d = new;
  C #(6)::Inner h;
  C #(9)::Inner h2;
  initial begin
    h = new;
    h2 = new;
    `checkd(h.x + C#(6)::Inner::LP, 24);
    `checkd(h2.x, 18);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
