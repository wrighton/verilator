// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  function automatic int cf(int x);
    return x - 3;
  endfunction
  bit [7:0] w;
  initial begin
    // A position from a constant function, partly out of range
    force w[cf(1)+:2] = 2'b11;
    #1;
    release w[cf(1)+:2];
    $finish;
  end
endmodule
