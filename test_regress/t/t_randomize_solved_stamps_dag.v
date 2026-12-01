// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Objects of 12 classes, each held by two handles of the one before, reached through a handle
// of a base class that only a derived class declares, the last holding one of the first class,
// so that all of them form a cycle, and a cycle of two other classes: a successful call marks
// each object it solved once, so its code grows with the classes, not with the paths to them
// (see the .py)

typedef class CycA;
typedef class Lvl1;
typedef class Lvl2;
typedef class Lvl3;
typedef class Lvl4;
typedef class Lvl5;
typedef class Lvl6;
typedef class Lvl7;
typedef class Lvl8;
typedef class Lvl9;
typedef class Lvl10;
typedef class Lvl11;
typedef class Lvl12;

class CycB;
  rand bit [7:0] v;
  rand CycA a;
  constraint c {if (a != null) a.v != v;}
endclass

class CycA;
  rand bit [7:0] v;
  rand CycB b;
  constraint c {if (b != null) v < b.v;}
endclass

class Lvl12;
  rand bit [7:0] v;
  rand CycA cyc;
  rand Lvl1 back;
  constraint c {
    v < 8'd200;
    if (cyc != null) v < cyc.v;
    if (back != null) back.v != v;
  }
endclass

class Lvl11;
  rand bit [7:0] v;
  rand Lvl12 left;
  rand Lvl12 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl10;
  rand bit [7:0] v;
  rand Lvl11 left;
  rand Lvl11 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl9;
  rand bit [7:0] v;
  rand Lvl10 left;
  rand Lvl10 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl8;
  rand bit [7:0] v;
  rand Lvl9 left;
  rand Lvl9 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl7;
  rand bit [7:0] v;
  rand Lvl8 left;
  rand Lvl8 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl6;
  rand bit [7:0] v;
  rand Lvl7 left;
  rand Lvl7 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl5;
  rand bit [7:0] v;
  rand Lvl6 left;
  rand Lvl6 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl4;
  rand bit [7:0] v;
  rand Lvl5 left;
  rand Lvl5 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl3;
  rand bit [7:0] v;
  rand Lvl4 left;
  rand Lvl4 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl2;
  rand bit [7:0] v;
  rand Lvl3 left;
  rand Lvl3 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl1;
  rand bit [7:0] v;
  rand Lvl2 left;
  rand Lvl2 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Base;
  rand bit [7:0] v;
endclass

class Node extends Base;
  rand Base next;
  rand Lvl1 branch;
  constraint c {
    if (next != null) v < next.v;
    if (branch != null) v < branch.v;
  }
endclass

module t;
  initial begin
    automatic Node root = new;
    automatic Node child = new;
    automatic CycA ca = new;
    automatic CycB cb = new;
    automatic CycA ca2 = new;
    automatic Lvl1 l1 = new;
    automatic Lvl1 l1_back = new;
    automatic Lvl2 l2 = new;
    automatic Lvl3 l3 = new;
    automatic Lvl4 l4 = new;
    automatic Lvl5 l5 = new;
    automatic Lvl6 l6 = new;
    automatic Lvl7 l7 = new;
    automatic Lvl8 l8 = new;
    automatic Lvl9 l9 = new;
    automatic Lvl10 l10 = new;
    automatic Lvl11 l11 = new;
    automatic Lvl12 l12 = new;
    int res;
    int back_values[bit [7:0]];
    root.next = child;
    child.branch = l1;
    l1.left = l2;
    l1.right = l2;
    l2.left = l3;
    l2.right = l3;
    l3.left = l4;
    l3.right = l4;
    l4.left = l5;
    l4.right = l5;
    l5.left = l6;
    l5.right = l6;
    l6.left = l7;
    l6.right = l7;
    l7.left = l8;
    l7.right = l8;
    l8.left = l9;
    l8.right = l9;
    l9.left = l10;
    l9.right = l10;
    l10.left = l11;
    l10.right = l11;
    l11.left = l12;
    l11.right = l12;
    l12.cyc = ca;
    l12.back = l1_back;
    ca.b = cb;
    cb.a = ca2;
    repeat (5) begin
      res = root.randomize();
      `checkd(res, 1);
      `checkd(root.v < child.v, 1'b1);
      `checkd(child.v < l1.v, 1'b1);
      `checkd(l1.v < l2.v, 1'b1);
      `checkd(l2.v < l3.v, 1'b1);
      `checkd(l3.v < l4.v, 1'b1);
      `checkd(l4.v < l5.v, 1'b1);
      `checkd(l5.v < l6.v, 1'b1);
      `checkd(l6.v < l7.v, 1'b1);
      `checkd(l7.v < l8.v, 1'b1);
      `checkd(l8.v < l9.v, 1'b1);
      `checkd(l9.v < l10.v, 1'b1);
      `checkd(l10.v < l11.v, 1'b1);
      `checkd(l11.v < l12.v, 1'b1);
      `checkd(l12.v < ca.v, 1'b1);
      `checkd(ca.v < cb.v, 1'b1);
      `checkd(cb.v != ca2.v, 1'b1);
      `checkd(l1_back.v != l12.v, 1'b1);
      back_values[l1_back.v] = 1;
    end
    // The object closing the cycle is randomized in each call
    `checkd(back_values.size() > 1, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
