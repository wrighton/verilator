// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A specialization of a package class qualified by its package, in a class extending a
// specialization of a parameterized class
package p;
  class item #(
      int W = 8
  );
    bit [W-1:0] data;
  endclass
endpackage

class base #(
    type T = int
);
endclass

class chk extends base #(int);
  p::item #(4) it;
endclass

module t;
  initial begin
    automatic chk c = new;
    c.it = new;
    `checkd($bits(c.it.data), 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
