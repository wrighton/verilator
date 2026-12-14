// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  int src[$][2][$];
  int dst[$][2][$:1];
  assign dst = src;
  initial begin
    int psrc[][3][$:3];
    int pdst[][3][$:1];
    pdst = psrc;
  end

  // Also as an argument
  function automatic int fin(int x[$][2][$:1]);
    return x.size();
  endfunction
  initial begin
    int n;
    n = fin(src);
  end

  // Bounds written as expressions
  localparam int A = 3;
  localparam int B = 2;
  initial begin
    int xsrc[$][2][$:A-1];
    int xdst[$][2][$:B-1];
    xdst = xsrc;
  end
endmodule
