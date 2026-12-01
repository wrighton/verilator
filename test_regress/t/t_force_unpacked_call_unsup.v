// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  logic [7:0] arr[3];
  logic [7:0] a = 8'h3;

  function automatic logic [7:0] f(logic [7:0] v);
    return v + 8'h1;
  endfunction

  initial begin
    force arr = '{f(a), 8'h2, f(8'h5)};
  end
endmodule
