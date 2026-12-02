// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A static rand member of another class is a state variable of a randomize() while the object
// randomized reaches no object of that class (IEEE 1800-2023 18.4): in class constraints and in
// inline constraints, a scalar or an array, also an array its class constrains the size of

class Item;
  static rand bit [7:0] s;
  static rand bit [7:0] q[$];
endclass

// Constraints reading the statics, of an object holding an Item
class Reads;
  rand Item m;
  rand bit [3:0] w;
  constraint c {
    foreach (Item::q[i]) Item::q[i] < 8'd20;
    Item::s < 8'd30;
  }
endclass

class Violates;
  rand Item m;
  constraint c {Item::q[0] > 8'd20;}
endclass

class ViolatesScalar;
  rand Item m;
  constraint c {Item::s > 8'd200;}
endclass

// Sized by its own class, which the holder's object may hold
class Sized;
  static rand bit [7:0] z[$];
  constraint c {
    z.size() == 3;
    foreach (z[i]) z[i] < 8'd10;
  }
endclass

class SizedHolder;
  rand Sized m;
  rand bit [3:0] w;
endclass

// Through an array of handles of more than one dimension
class Deep;
  rand Item a[2:3][4:2];
  constraint c {Item::s > 8'd200;}
endclass

// Through a cycle of classes of rand class handles
typedef class CycB;
class CycA;
  rand CycB b;
endclass
class CycB;
  rand CycA a;
  rand Item o;
endclass
class CycHolder;
  rand CycA a;
  constraint c {Item::s > 8'd200;}
endclass

// Reached or not by the handles pre_randomize() leaves
class PreMake;
  rand Item m;
  constraint c {Item::s > 8'd200;}
  function void pre_randomize();
    m = new;
  endfunction
endclass

class PreDrop;
  rand Item m;
  constraint c {Item::s > 8'd200;}
  function new();
    m = new;
  endfunction
  function void pre_randomize();
    m = null;
  endfunction
endclass

// No handle to an Item: its statics are state in inline constraints, taken by value
class NoHandle;
  rand bit [3:0] b;
  constraint c {b < 4'd5;}
endclass

// Inline size constraints on the static array of a class whose object the object does not have:
// a state variable, so its size is the array's (IEEE 1800-2023 18.4, 18.5.8)
class InlItem;
  static rand bit [7:0] q[$];
endclass

class InlHolder;
  rand InlItem m;
  rand bit [3:0] w;
endclass

module t;
  initial begin
    automatic Reads r = new;
    automatic Violates v = new;
    automatic ViolatesScalar vs = new;
    automatic SizedHolder sh = new;
    automatic NoHandle nh = new;
    automatic Deep d = new;
    automatic CycHolder ch = new;
    automatic PreMake pm = new;
    automatic PreDrop pd = new;
    int ok;

    // Not reached: state variables, read as they are, not written
    Item::q = '{8'd1, 8'd2, 8'd3, 8'd4};
    Item::s = 8'd25;
    ok = r.randomize();
    `checkd(ok, 1);
    `checkd(Item::q.size(), 4);
    `checkd(Item::q[0], 1);
    `checkd(Item::q[3], 4);
    `checkd(Item::s, 25);
    ok = v.randomize();
    `checkd(ok, 0);
    `checkd(Item::q[0], 1);
    ok = vs.randomize();
    `checkd(ok, 0);
    `checkd(Item::s, 25);
    ok = r.randomize() with {Item::q[1] > 8'd20;};
    `checkd(ok, 0);
    `checkd(Item::q[1], 2);
    ok = r.randomize() with {foreach (Item::q[i]) Item::q[i] > 8'd20;};
    `checkd(ok, 0);
    `checkd(Item::q[2], 3);
    ok = r.randomize() with {Item::s > 8'd200;};
    `checkd(ok, 0);
    `checkd(Item::s, 25);
    ok = r.randomize() with {Item::s == 8'd25;};
    `checkd(ok, 1);

    // Reached: random variables
    r.m = new;
    v.m = new;
    vs.m = new;
    repeat (8) begin
      ok = r.randomize();
      `checkd(ok, 1);
      foreach (Item::q[i]) `checkd(Item::q[i] < 8'd20, 1'b1);
      `checkd(Item::s < 8'd30, 1'b1);
    end
    ok = v.randomize();
    `checkd(ok, 1);
    `checkd(Item::q[0] > 8'd20, 1'b1);
    ok = vs.randomize();
    `checkd(ok, 1);
    `checkd(Item::s > 8'd200, 1'b1);
    ok = r.randomize() with {Item::s == 8'd7;};
    `checkd(ok, 1);
    `checkd(Item::s, 7);

    // A size its class constrains: kept while not reached
    Sized::z = '{8'd50, 8'd60};
    ok = sh.randomize();
    `checkd(ok, 1);
    `checkd(Sized::z.size(), 2);
    `checkd(Sized::z[0], 50);
    sh.m = new;
    ok = sh.randomize();
    `checkd(ok, 1);
    `checkd(Sized::z.size(), 3);
    foreach (Sized::z[i]) `checkd(Sized::z[i] < 8'd10, 1'b1);

    // Through an array of more than one dimension, and a cycle
    Item::s = 8'd25;
    ok = d.randomize();
    `checkd(ok, 0);
    `checkd(Item::s, 25);
    ch.a = new;
    ch.a.b = new;
    ok = ch.randomize();
    `checkd(ok, 0);
    `checkd(Item::s, 25);
    d.a[3][2] = new;
    ok = d.randomize();
    `checkd(ok, 1);
    `checkd(Item::s > 8'd200, 1'b1);
    Item::s = 8'd25;
    ch.a.b.o = new;
    ok = ch.randomize();
    `checkd(ok, 1);
    `checkd(Item::s > 8'd200, 1'b1);

    Item::s = 8'd25;
    ok = pd.randomize();
    `checkd(ok, 0);
    `checkd(Item::s, 25);
    ok = pm.randomize();
    `checkd(ok, 1);
    `checkd(Item::s > 8'd200, 1'b1);

    // The size of a static of a class the object has no handle to
    Item::q = '{8'd1, 8'd2, 8'd3};
    ok = nh.randomize() with {32'(b) == Item::q.size();};
    `checkd(ok, 1);
    `checkd(nh.b, 3);
    ok = nh.randomize() with {Item::q.size() == 5;};
    `checkd(ok, 0);
    `checkd(Item::q.size(), 3);

    begin
      automatic InlHolder ih = new;
      automatic int inl_ok;
      InlItem::q = '{8'd1};
      inl_ok = ih.randomize() with {InlItem::q.size() == 1;};
      `checkd(inl_ok, 1);
      `checkd(InlItem::q.size(), 1);
      `checkd(InlItem::q[0], 1);
      inl_ok = ih.randomize() with {InlItem::q.size() == 4;};
      `checkd(inl_ok, 0);
      `checkd(InlItem::q.size(), 1);
      `checkd(InlItem::q[0], 1);
      ih.m = new;
      inl_ok = ih.randomize() with {InlItem::q.size() == 4;};
      `checkd(inl_ok, 1);
      `checkd(InlItem::q.size(), 4);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
