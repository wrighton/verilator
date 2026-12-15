// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  // An assignment pattern without a type takes the target's element type, so is not an
  // element of an array of other elements beside it
  initial begin
    shortint sq[$];
    int q[$];
    bit s;
    bit s2;
    q = {s ? sq : '{default: 1'b1}};
    q = {s ? sq : (s2 ? '{default: 1'b1} : '{0: 1'b1, default: 1'b0})};
  end

  initial begin
    logic [6:0] q7[$];
    logic [7:0] r[$];
    bit s;
    r = {s ? q7 : '{7: 1'b1, default: 1'b0}};
    r = {s ? q7 : (s ? '{7: 1'b1, default: 1'b0} : 8'h40)};
  end
endmodule
