// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef shortint words_t[$];

  initial begin
    automatic string s = "cd";
    automatic words_t words;
    words = words_t'(s);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
