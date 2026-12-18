// DESCRIPTION: Verilator: Verilog Test module
//
// Constant selects of elements of an array of interface instances by indexes with width
// warnings, each reported once with the text of a select of another array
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
  virtual ifc w[2];
  for (genvar k = 0; k < 2; ++k) begin : g
    initial w[k] = i[k+2'd0];
  end
  initial begin
    v = i[2'd0+4'd1];
    v = i[3'd1-4'd1];
  end
endmodule
