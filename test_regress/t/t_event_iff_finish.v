// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A process waiting on an event with an 'iff' condition is not woken by an occurrence the
// process finishing the simulation triggers before it finishes

module t;
  event e;
  event a[2];
  int i = 1;
  bit en = 1'b1;
  always @(e iff en) $error("woken after $finish");
  always @(a[i] iff en) $error("woken after $finish");
  initial begin
    #1;
    ->e; ->a[i];
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
