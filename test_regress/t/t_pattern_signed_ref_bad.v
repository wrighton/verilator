// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

typedef logic signed [7:0] s8_t;
typedef logic [7:0] u8_t;
typedef struct packed signed {
  logic [2:0] h;
  logic [3:0] l;
} ss7_t;

module sref (
    ref s8_t x
);
endmodule

module uref (
    ref u8_t x
);
endmodule

module lref (
    ref logic [6:0] x
);
endmodule

module t;
  logic hi;
  // An assignment pattern is not a variable, whatever its signedness
  sref s (.x(s8_t '{7: hi, default: 1'b0}));
  uref u (.x(u8_t '{7: hi, default: 1'b0}));
  // Nor is one of another type, or an untyped one
  logic [2:0] h;
  logic [3:0] l;
  lref l1 (.x(ss7_t '{h, l}));
  lref l2 (.x('{h, l}));
endmodule
