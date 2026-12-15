// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

typedef logic [1:0] dt_t;
typedef logic [2:0] other_t;

class C;
endclass

module sub_in (
    input dt_t i
);
endmodule

module sub_out (
    output dt_t o
);
endmodule

module sub_io (
    inout dt_t io
);
endmodule

module sub_ref (
    ref dt_t r
);
endmodule

module t;
  sub_in u_in (.i(dt_t));  // <--- Error: data type
  sub_in u_in_other (.i(other_t));  // <--- Error: data type
  sub_out u_out (.o(dt_t));  // <--- Error: data type
  sub_out u_out_other (.o(other_t));  // <--- Error: data type
  sub_io u_io (.io(dt_t));  // <--- Error: data type
  sub_ref u_ref (.r(dt_t));  // <--- Error: data type
  sub_ref u_ref_other (.r(other_t));  // <--- Error: data type
  sub_ref u_ref_class (.r(C));  // <--- Error: data type
endmodule
