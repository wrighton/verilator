// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A randomize() with of an object of a derived class, through a handle of its base class, holds
// its inline constraints, of a variable randomized, and of one of rand_mode off, which keeps its
// value

class Base;
  rand bit [3:0] q;
  constraint base_c {q < 4'd10;}
endclass

class Derived extends Base;
  bit tag[1];
  constraint marker_c {if (tag[0]) q < 4'd9;}
endclass

module t;
  initial begin
    Derived d;
    Base b;
    int randomize_result;
    d = new;
    b = d;
    d.marker_c.constraint_mode(0);
    repeat (20) begin
      randomize_result = b.randomize() with {q == 4'd2;};
      `checkd(randomize_result, 1);
      `checkd(d.q, 2);
    end
    d.q = 4'd1;
    d.q.rand_mode(0);
    randomize_result = b.randomize() with {q == 4'd1;};
    `checkd(randomize_result, 1);
    `checkd(d.q, 1);
    randomize_result = b.randomize() with {q == 4'd2;};
    `checkd(randomize_result, 0);
    `checkd(d.q, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
