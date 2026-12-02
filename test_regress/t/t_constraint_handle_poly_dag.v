// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Objects of 16 classes, each held by two handles of the one before, reached through a handle
// of a base class that only a derived class declares: each object is solved once, so the cost
// grows with the objects, not with the paths to them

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
typedef class Lvl13;
typedef class Lvl14;
typedef class Lvl15;
typedef class Lvl16;

class Lvl16;
  rand bit [7:0] v;
  constraint c {v < 8'd200;}
endclass

class Lvl15;
  rand bit [7:0] v;
  rand Lvl16 left;
  rand Lvl16 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl14;
  rand bit [7:0] v;
  rand Lvl15 left;
  rand Lvl15 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl13;
  rand bit [7:0] v;
  rand Lvl14 left;
  rand Lvl14 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
  }
endclass

class Lvl12;
  rand bit [7:0] v;
  rand Lvl13 left;
  rand Lvl13 right;
  constraint c {
    v < 8'd200;
    if (left != null) v < left.v;
    if (right != null) v < right.v;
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

// A failed call runs no post_randomize() of an object held by a handle only a derived class
// declares (IEEE 1800-2023 18.6.3)
class PostBase;
  rand bit [6:0] v;
  int pre;
  int post;
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class PostLeaf;
  rand bit [6:0] v;
endclass

class PostNode extends PostBase;
  rand PostBase next;
  rand PostLeaf leaf;
  bit fail;
  constraint c {
    if (leaf != null) leaf.v == v;
    if (fail) {
      v == 1;
      v == 2;
    }
  }
endclass

// A chain of 512 objects of a derived class, each holding the one before by a handle of the
// base class that only the derived class declares: each object is solved once, in one solve
class ChainItem;
  rand bit [15:0] n;
endclass

class ChainLink extends ChainItem;
  rand ChainItem back;
  constraint c {if (back != null) back.n <= n;}
endclass

module t;
  initial begin
    automatic Node root = new;
    automatic Node child = new;
    int res;
    automatic Lvl1 l1 = new;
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
    automatic Lvl13 l13 = new;
    automatic Lvl14 l14 = new;
    automatic Lvl15 l15 = new;
    automatic Lvl16 l16 = new;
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
    l12.left = l13;
    l12.right = l13;
    l13.left = l14;
    l13.right = l14;
    l14.left = l15;
    l14.right = l15;
    l15.left = l16;
    l15.right = l16;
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
      `checkd(l12.v < l13.v, 1'b1);
      `checkd(l13.v < l14.v, 1'b1);
      `checkd(l14.v < l15.v, 1'b1);
      `checkd(l15.v < l16.v, 1'b1);
    end
    begin
      automatic PostNode top = new;
      automatic PostNode child = new;
      top.next = child;
      top.leaf = new;
      top.fail = 1;
      child.v = 7'd123;
      res = top.randomize();
      `checkd(res, 0);
      `checkd(child.pre, 1);
      `checkd(child.post, 0);
      `checkd(child.v, 7'd123);
      top.fail = 0;
      res = top.randomize();
      `checkd(res, 1);
      `checkd(child.pre, 2);
      `checkd(child.post, 1);
    end
    begin
      automatic ChainLink links[512];
      foreach (links[i]) links[i] = new;
      for (int i = 1; i < 512; ++i) links[i].back = links[i-1];
      res = links[511].randomize();
      `checkd(res, 1);
      for (int i = 1; i < 512; ++i) `checkd(links[i-1].n <= links[i].n, 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
