// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

module t;
  // verilator lint_off PINMISSING
  sub_p1_real sub_p1_real ();
  sub_p0_real sub_p0_real ();
  sub_p1_struct_real sub_p1_struct_real ();
  sub_p0_array_real sub_p0_array_real ();
  // verilator lint_on PINMISSING
endmodule

`unconnected_drive pull1
module sub_p1_real (
    input real i
);
endmodule

`unconnected_drive pull0
module sub_p0_real (
    input real i
);
endmodule

typedef struct {
  logic a;
  real r;
} sr_t;

`unconnected_drive pull1
module sub_p1_struct_real (
    input sr_t i
);
endmodule

`unconnected_drive pull0
module sub_p0_array_real (
    input real i[2]
);
endmodule

`nounconnected_drive
