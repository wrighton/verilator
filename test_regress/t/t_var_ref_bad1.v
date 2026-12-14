// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2018 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// Make sure type errors aren't suppressable
// verilator lint_off WIDTH

module t;

  bit bad_parent;
  sub sub (.bad_sub_ref(bad_parent));  // Type mismatch

  int bad_nested_parent[$][$];
  sub_nested sub_nested (.bad_sub_ref(bad_nested_parent));  // Element type mismatch

endmodule

module sub (
    ref real bad_sub_ref
);
endmodule

module sub_nested (
    ref int bad_sub_ref[][$]
);
endmodule
