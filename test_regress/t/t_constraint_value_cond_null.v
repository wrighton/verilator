// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Item;
  bit flag;
  rand bit [6:0] v;
endclass

class ValueConditional;
  Item item;
  rand bit pick;
  // This is a value conditional, not an if/implication guard. Turning its invalid
  // condition into #b0 would make the enclosing logical negation spuriously true.
  constraint c {!((item.flag == 1) ? pick : 1'b0);}
endclass

// A '?:' of a value evaluates its condition, also with a random arm, before either arm
class Selector;
  Item a;
  Item b;
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_y {y > 7'd90;}
  constraint c {x == ((a.v > 3 && b.v > 3) ? y : 7'd2);}
endclass

// As is a selector whose evaluation reads through a null handle itself
class SelectorWith;
  Item items[3];
  int a[3] = '{1, 2, 3};
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_y {y > 7'd90;}
  constraint c {x == ((a.sum() with (int'(items[item.index].v) * item) > 0) ? y : 7'd2);}
endclass

// Neither is a selector of a constraint turned off, nor one reading an element out of range,
// which reads the default
class SelectorOff;
  Item a;
  bit [3:0] st[3] = '{1, 2, 3};
  int k = 5;
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_y {y > 7'd90;}
  constraint c_null {x == ((a.v > 3) ? y : 7'd2);}
  constraint c_range {x == ((st[k] == 0) ? y : 7'd3);}
endclass

module t;
  initial begin
    automatic int res;
    begin
      automatic ValueConditional v = new;
      res = v.randomize();
      $display("randomize=%0d", res);
    end
    // Test: a selector reading a null handle fails randomize(), not the simulation
    begin
      automatic Selector s = new;
      s.b = new;
      s.b.v = 7'd2;
      res = s.randomize();
      `checkd(res, 0);
      s.a = new;
      s.a.v = 7'd5;
      s.b.v = 7'd5;
      res = s.randomize();
      `checkd(res, 1);
      `checkd(s.x, s.y);
      s.a.v = 7'd2;
      s.b = null;
      res = s.randomize();
      `checkd(res, 1);
      `checkd(s.x, 7'd2);
    end
    begin
      automatic SelectorWith s = new;
      s.items[0] = new;
      s.items[2] = new;
      res = s.randomize();
      `checkd(res, 0);
      s.items[1] = new;
      s.items[1].v = 7'd1;
      res = s.randomize();
      `checkd(res, 1);
      `checkd(s.x, s.y);
    end
    // Test: an error neither of a selector turned off nor of one out of range
    begin
      automatic SelectorOff s = new;
      s.c_null.constraint_mode(0);
      res = s.randomize();
      `checkd(res, 1);
      `checkd(s.x, s.y);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
