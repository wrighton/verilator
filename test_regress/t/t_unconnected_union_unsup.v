// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

typedef union {
  logic [2:0] a;
  logic [2:0] b;
} uunion_t;

typedef struct {
  logic x;
  uunion_t u;
} sunion_t;

module t;
  wire [2:0] o;
  wire os;
  // verilator lint_off PINMISSING
  sub sub (.o);
  sub_s sub_s (.o(os));
  // verilator lint_on PINMISSING
endmodule

`unconnected_drive pull1
module sub (
    input uunion_t iu,
    output wire [2:0] o
);
  assign o = iu.a;
endmodule

module sub_s (
    input sunion_t is,
    output wire o
);
  assign o = is.x;
endmodule
`nounconnected_drive
