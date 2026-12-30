// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A value cut to the width of a constructor's argument, read from C++ at an output

class Holder;
  logic [3:0] value;
  function new(input logic [3:0] i);
    value = i;
  endfunction
endclass

module t (
    input logic [7:0] wide,
    output logic [3:0] held,
    output logic same
);
  always_comb begin
    automatic Holder holder;
    // verilator lint_off WIDTHTRUNC
    holder = new(wide);
    // verilator lint_on WIDTHTRUNC
    held = holder.value;
    same = holder.value == wide[3:0];
  end
endmodule
