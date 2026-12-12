// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A cast to string passed to a constant reference argument. IEEE 1800-2023 13.5.2 requires a
// variable there; Verilator accepts the cast with a NONSTD warning, which must still only
// read its operand.

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;
  string sa[int];

  function automatic int strLen(const ref string s);
    return s.len();
  endfunction

  initial begin
    // Reading a missing element adds no element
    `checkd(strLen(string'(sa[1])), 0);
    `checkd(sa.exists(1), 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
