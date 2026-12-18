// DESCRIPTION: Verilator: Verilog Test module
//
// A constant select of an element of an array of interface instances by an index with a width
// warning, waived by its text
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
  initial v = i[2'd0+4'd1];
endmodule
