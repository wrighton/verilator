// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A path through an instance, from the name of a function of this module, the name of this
// module too, reads that instance

module leaf #(
    parameter int P = 9
);
  logic [P-1:0] x;
endmodule

module t;
  leaf #(.P(22)) one ();
  function automatic int t();
    return 1;
  endfunction

  initial begin
    one.x = '1;
    `checkh($bits(t.one.x), 22);
    `checkh(t.one.x, 22'h3fffff);
    `checkh(t(), 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
