// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A const ref argument that is a cast or other expression of a missing associative array
// element is a new value, so is not warned of

module t;
  function automatic int peek(const ref int e);
    return e;
  endfunction

  // Of a const array
  const int caa[int] = '{1: 1};
  initial begin
    `checkd(peek(signed'(caa[1])), 1);
    `checkd(peek(caa[2] + 0), 0);
    `checkd(peek(int'(int'(caa[3]))), 0);
  end

  // Of an array passed by const ref
  function automatic int forward(const ref int aa[int], input int k);
    return peek(32'(aa[k])) + peek(signed'(aa[k])) + peek(int'(int'(aa[k]))) +
        peek(int'(aa[k] + 0));
  endfunction
  initial begin
    int ref_aa[int];
    `checkd(forward(ref_aa, 5), 0);
    `checkd(ref_aa.exists(5), 0);
  end

  // Of an array written there
  int aa[int];
  initial begin
    `checkd(peek(signed'(aa[3])), 0);
    `checkd(peek(aa[6] + 0), 0);
    `checkd(peek(aa[7] | 0), 0);
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
