// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Selects other than ordinary reads and writes at a variable index keep using only the index bits
// that address an element: an event element, a constant index, a forced element and an index
// with X or Z bits. Where that selects a valid element for an index past the end, the checks
// compare against the explicitly truncated index; that is current behavior, which constant and
// forced selects past the end are to stop having.
module t;
  event e[4];
  int i = 1;
  int woke = 0;
  int a[4];
  localparam int P[4] = '{41, 42, 43, 44};
  localparam int C = 5;
  // verilator lint_off SELRANGE
  localparam int PAST = P[5];
  // verilator lint_on SELRANGE

  initial begin
    @(e[i]);
    ++woke;
  end

  // A signed index into an event array with a negative bound; the parent's behavior, which does
  // not wake the waiter on en[-1], is not checked
  event en[-2:5];
  bit signed [1:0] si = -1;
  int wokeNeg = 0;
  initial begin
    @(en[si]);
    ++wokeNeg;
  end

  initial begin
    a = '{1, 2, 3, 4};
    #1;
    ->e[1];
    #1;
    `checkd(woke, 1);
    ->en[-1];
    #1;
`ifdef VERILATOR
    // Current behavior of this simulator only, which others do not share
    `checkd(PAST, P[2'(5)]);
    // verilator lint_off SELRANGE
    `checkd(a[C], a[2'(C)]);
    force a[5] = 41;
    #1;
    `checkd(a[2'(5)], 41);
    release a[5];
    a[2'(5)] = 7;
    `checkd(a[2'(5)], 7);
    // verilator lint_off WIDTHTRUNC
    `checkd(a[3'bx01], a[2'b01]);
    // verilator lint_on WIDTHTRUNC
    // verilator lint_on SELRANGE
`endif
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
