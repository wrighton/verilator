// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// What would use a reference after the call is an error also if STATICREF is off

// verilator lint_off STATICREF
// verilator lint_off IEEEMAYDEPRECATE

module t;
  int value;
  int value2;

  task nonBlocking(ref int x);
    x <= 1;
  endtask
  task continuous(ref int x);
    assign x = value2;
  endtask

  task named(ref int x);
    x = x + 1;
  endtask

  initial begin
    nonBlocking(value);
    continuous(value);
    named(value);
    value2 = named.x;
  end
endmodule
