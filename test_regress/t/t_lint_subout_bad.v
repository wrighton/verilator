// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2019 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// verilator lint_off UNDRIVEN

typedef enum logic [32:0] {
  E0,
  E1
} e_t;

module t;
  wire sig;
  sub sub0 (.out(33'b0));
  sub sub1 (.out({32'b0, sig}));
  sub sub2 (.out({32'b1, sig}));
  sub_e sub3 (.out(E1));
endmodule

module sub (
    output reg [32 : 0] out
);
endmodule

module sub_e (
    output e_t out
);
endmodule
