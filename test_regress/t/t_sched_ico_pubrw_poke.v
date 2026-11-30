// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t (
    output int obs
);
  import "DPI-C" pure function int count(int value);
  int x  /*verilator public_flat_rw*/ = 1;
  // Public variables written by input combinational logic, which C++ code may also write
  int y  /*verilator public_flat_rw*/;
  int z  /*verilator public_flat_rw*/;
  assign y = x + 1;
  always_comb z = y * 3;
  // A reader counting its runs
  assign obs = count(z);
endmodule
