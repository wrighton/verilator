// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A rand handle of a base class whose type derives from it, so objects of the derived class
// hold handles of their own class

typedef class Derived;

class Base;
  rand bit [3:0] v;
  rand Derived d;
  constraint c_v {v < 4'd3;}
endclass

class Derived extends Base;
endclass

class Top;
  rand Base b;
  rand bit [3:0] w;
  constraint c_w {b.v < w;}
endclass

module t;
  initial begin
    automatic Top tp = new;
    automatic Base bs = new;
    int res;
    tp.b = new;
    tp.b.d = new;
    bs.d = new;
    repeat (10) begin
      res = tp.randomize();
      `checkd(res, 1);
      `checkd(tp.b.v < 4'd3, 1'b1);
      `checkd(tp.b.v < tp.w, 1'b1);
      `checkd(tp.b.d.v < 4'd3, 1'b1);
      res = bs.randomize();
      `checkd(res, 1);
      `checkd(bs.v < 4'd3, 1'b1);
      `checkd(bs.d.v < 4'd3, 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
