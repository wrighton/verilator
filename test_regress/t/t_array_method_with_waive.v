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

  // Suppressed in source
  initial begin
    first_t waived[$];
    /* verilator lint_off ARRAYWITH */
    waived.sort();
    /* verilator lint_on ARRAYWITH */
  end
endmodule

module sub #(
    parameter type T = int
);
  initial begin
    T entries[$];
    entries.sort();
  end
endmodule
