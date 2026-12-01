// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A bit-stream cast of a string whose bits are not a whole number of the elements of a dynamic
// array is an error at run time, once its size is known (IEEE 1800-2023 6.24.3)
module t;
  typedef bit [5:0] six_t[];

  initial begin
    automatic string s = "ab";
    automatic six_t six;
    six = six_t'(s);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
