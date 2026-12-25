// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A hierarchical name of a reference argument is an error also if STATICREF is off

// verilator lint_off STATICREF

module t;
  int value;
  int value2;

  task named(ref int x);
    x = x + 1;
  endtask

  initial begin
    named(value);
    value2 = t.named.x;
    t.named.x = 2;
  end
endmodule
