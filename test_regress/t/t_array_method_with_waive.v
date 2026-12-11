// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

module t;
  typedef struct {int id;} first_t;
  typedef struct {int id;} second_t;

  // One call site, two element types; the .vlt waives one of them
  sub #(.T(first_t)) u_first ();
  sub #(.T(second_t)) u_second ();
endmodule

module sub #(
    parameter type T = int
);
  initial begin
    T entries[$];
    entries.sort();
  end
endmodule
