// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

typedef struct {logic [1:0] f;} us_t;

module sub (
    ref logic [1:0] r
);
endmodule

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
  wire [1:0] w;
  logic [1:0] a, b;
  sub u_net (.r(w));  // <--- Error: net
  sub u_expr (.r(a & b));  // <--- Error: expression
  sub u_const (.r(2'b01));  // <--- Error: expression
  sub u_stream (.r({<<{a}}));  // <--- Error: streaming
  sub u_concat (.r({a[0], b[1]}));  // <--- Error: concatenation
  // An assignment pattern, signed or unsigned, typed or not, is not a variable
  logic hi;
  logic [2:0] h;
  logic [3:0] l;
  sref u_pat_signed (.x(s8_t'{7: hi, default: 1'b0}));  // <--- Error: pattern
  uref u_pat_unsigned (.x(u8_t'{7: hi, default: 1'b0}));  // <--- Error: pattern
  lref u_pat_struct (.x(ss7_t'{h, l}));  // <--- Error: pattern
  lref u_pat_untyped (.x('{h[2], h[1], h[0], l[3], l[2], l[1], l[0]}));  // <--- Error: pattern

  // Legal connections
  logic [1:0] v;
  logic [1:0] arr[2];
  logic idx;
  us_t us;
  sub u_var (.r(v));
  sub u_elem (.r(arr[idx]));
  sub u_member (.r(us.f));
  wire widx;
  sub u_elem_widx (.r(arr[widx]));
endmodule
