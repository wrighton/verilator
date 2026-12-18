// DESCRIPTION: Verilator: Verilog Test module
//
// Constant selects of elements outside an array of interface instances, one by an expression
// with a width warning
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface ifc;
  logic [7:0] x;
endinterface

module t;
  ifc i[-2:1] ();
  virtual ifc v;
  initial begin
    v = i[2];
    v = i[-3];
    // Its width warning, reported once
    v = i[2'd1+4'd9];
  end
endmodule
