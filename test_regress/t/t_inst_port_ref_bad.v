// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

typedef struct {logic [1:0] f;} us_t;

class C;
endclass

package pk;
  class C;
  endclass
endpackage

module sub (
    ref logic [1:0] r
);
endmodule

module io_pass (
    inout [1:0] x
);
  sub u_io (.r(x));  // <--- Error: an inout port without a kind is a net
endmodule

module t;
  wire [1:0] w;
  logic [1:0] a, b;
  sub u_net (.r(w));  // <--- Error: net
  sub u_expr (.r(a & b));  // <--- Error: expression
  sub u_const (.r(2'b01));  // <--- Error: expression
  sub u_stream (.r({<<{a}}));  // <--- Error: streaming
  sub u_concat (.r({a[0], b[1]}));  // <--- Error: concatenation
  sub u_arr_concat[2] (.r({a[0], b[1]}));  // <--- Error: concatenation, for each instance
  tri [1:0] tw;
  sub u_tri (.r(tw));  // <--- Error: net
  io_pass u_io_pass (.x(w));
  sub u_class (.r(C));  // <--- Error: data type
  sub u_pk_class (.r(pk::C));  // <--- Error: data type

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
