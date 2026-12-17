// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An unpacked array is not assignment compatible with an integral argument's
// default (IEEE 1800-2023 7.6, 13.5.3)

module t;
  localparam int FIX[3:1] = '{1, 2, 3};

  function automatic int f(int a = FIX);
    return a;
  endfunction

  task automatic tk(input real r = FIX);
    $display("%f", r);
  endtask

  initial begin
    $display("%0d", f());
    tk();
  end
endmodule
