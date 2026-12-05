// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef enum bit [6:0] {
    A = 2,
    B = 4
  } e_t;

  initial begin
    bit [6:0] raw;
    string s;
    raw = 4;
    s = "a";
    randsequence(main)
      main: to_enum(raw) to_int(s);
      void to_enum(e_t v): { $display("%0d", v); };
      void to_int(int v): { $display("%0d", v); };
    endsequence
    $finish;
  end
endmodule
