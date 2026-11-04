// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Selects other than ordinary reads and writes at a variable index: an event element, a constant
// index past the end, a forced element and an index with Z bits
module t;
  event e[4];
  int i = 1;
  int woke = 0;
  int a[4];
  localparam int P[4] = '{41, 42, 43, 44};
  // verilator lint_off SELRANGE
  localparam int PAST = P[5];
  // verilator lint_on SELRANGE

  initial begin
    @(e[i]);
    ++woke;
  end

  initial begin
    a = '{1, 2, 3, 4};
    #1;
    ->e[1];
    #1;
    `checkd(woke, 1);
    `checkd(PAST == PAST, 1'b1);
    // verilator lint_off SELRANGE
    force a[5] = 41;
    #1;
    release a[5];
    `checkd(a[2'bz1] == a[2'bz1], 1'b1);
    // verilator lint_on SELRANGE
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
