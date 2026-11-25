// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// randomize() with an argument list in a continuous assignment: saving and restoring the
// rand_mode of the other members reads the object handle, so the assignment does not write it

class Item;
  rand bit [6:0] a;
  rand bit [6:0] b = 7'd99;
  constraint c {a < 7'd50;}
endclass

class Outer;
  Item it = new;
endclass

module t;
  Item item = new;
  Outer outer = new;
  int r1;
  int r2;
  assign r1 = item.randomize(a);
  assign r2 = outer.it.randomize(a);

  final begin
    `checkd(r1, 1);
    `checkd(item.a < 50, 1);
    `checkd(item.b, 99);
    `checkd(item.b.rand_mode(), 1);
    `checkd(r2, 1);
    `checkd(outer.it.a < 50, 1);
    `checkd(outer.it.b, 99);
    `checkd(outer.it.b.rand_mode(), 1);
    $write("*-* All Finished *-*\n");
  end

  initial #1 $finish;
endmodule
