// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Duplicate items of a case statement on a net with z bits, which an interface input also reads
interface ifc (
    input wire [1:0] d
);
endinterface

module t;
  wire [1:0] n = 2'b1z;
  ifc i (n);
  int sel;
  always_comb
    // verilator lint_off CASEWITHX
    case (n)
      2'b1z: sel = 1;
      2'b1z: sel = 2;
      default: sel = 9;
    endcase
  // verilator lint_on CASEWITHX
endmodule
