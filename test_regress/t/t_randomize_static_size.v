// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The size of a static rand array, one for all the objects, constrained by its class, solved
// with the object holding an object of the class, or with the object itself

class QueueElem;
  static rand bit [7:0] q[$];
  rand bit [3:0] v;
  constraint c {
    q.size() == 3;
    foreach (q[i]) q[i] < 8'd10;
  }
endclass

class QueueHolder;
  rand QueueElem m;
  rand bit [3:0] w;
  constraint k {w < 4'd9;}
  function new;
    m = new;
  endfunction
endclass

class DynElem;
  static rand bit [7:0] d[];
  rand bit [3:0] v;
  constraint c {
    d.size() inside {[2 : 4]};
    foreach (d[i]) d[i] > 8'd200;
  }
endclass

class DynHolder;
  rand DynElem m;
  rand DynElem n;
  function new;
    m = new;
    n = new;
  endfunction
endclass

// The elements of a static array of another class, whose size another class constrains, read
// by a class sizing a third: the array keeps its size, its elements solved
class MixLeaf;
  static rand bit [7:0] q[$];
  constraint c {foreach (q[i]) q[i] < 8'd25;}
endclass

class MixSizer;
  rand MixLeaf m;
  constraint c {MixLeaf::q.size() == 3;}
  function new;
    m = new;
  endfunction
endclass

class MixOther;
  static rand bit [7:0] r[$];
endclass

class MixHolder;
  rand MixLeaf m;
  rand MixOther o;
  constraint c {
    MixOther::r.size() == 4;
    foreach (MixLeaf::q[i]) MixLeaf::q[i] < 8'd20;
  }
  function new;
    m = new;
    o = new;
  endfunction
endclass

// The size and the elements of a static array of another class constrained by the holder only,
// or by a base class of it: the basic randomization of the object held does not randomize the
// elements again after the final solve
class OwnItem;
  static rand bit [7:0] q[$];
endclass

class OwnSizer;
  rand OwnItem m;
  constraint c {
    OwnItem::q.size() == 3;
    foreach (OwnItem::q[i]) OwnItem::q[i] < 8'd9;
  }
  function new;
    m = new;
  endfunction
endclass

class OwnBase;
  constraint c {
    OwnItem::q.size() == 2;
    foreach (OwnItem::q[i]) OwnItem::q[i] > 8'd240;
  }
endclass

class OwnDerived extends OwnBase;
  rand OwnItem m;
  function new;
    m = new;
  endfunction
endclass

// A member of a rand member object constrained by the holder only, in a class whose randomize()
// also solves the size of a static rand array of another class
package p;
  class E;
    static rand bit [6:0] bag[$];
    static rand bit [6:0] dyn[];
    int n;
    rand bit [6:0] leaf;
    constraint c {
      bag.size() == 1 + n;
      dyn.size() == 6 - (1 + n);
      foreach (bag[i]) bag[i] == 7'(13 + i);
      foreach (dyn[i]) dyn[i] == 7'(71 + i);
    }
  endclass
endpackage

package q;
  class E;
    static rand bit [6:0] bag[$];
    static rand bit [6:0] dyn[];
    int n;
    rand bit [6:0] leaf;
    constraint c {
      bag.size() == 2 + n;
      dyn.size() == 6 - (2 + n);
      foreach (bag[i]) bag[i] == 7'(13 + i);
      foreach (dyn[i]) dyn[i] == 7'(71 + i);
    }
  endclass
endpackage

class LeafHolder;
  rand p::E p0, p1;
  rand q::E q0, q1;
  constraint own {
    p0.leaf == 7'd27;
    q0.leaf == 7'd39;
  }
  function new;
    p0 = new;
    p1 = new;
    q0 = new;
    q1 = new;
  endfunction
endclass

module t;
  initial begin
    // Of a member object
    begin
      automatic QueueHolder h = new;
      int randomize_result;
      repeat (8) begin
        QueueElem::q.delete();
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(QueueElem::q.size(), 3);
        foreach (QueueElem::q[i]) `checkd(QueueElem::q[i] < 10, 1);
        `checkd(h.w < 9, 1);
      end
    end

    // With an inline constraint
    begin
      automatic QueueHolder h = new;
      int randomize_result;
      repeat (8) begin
        QueueElem::q.delete();
        randomize_result = h.randomize() with {w > 4'd2;};
        `checkd(randomize_result, 1);
        `checkd(QueueElem::q.size(), 3);
        foreach (QueueElem::q[i]) `checkd(QueueElem::q[i] < 10, 1);
        `checkd(h.w > 2 && h.w < 9, 1);
      end
    end

    // Of the object itself
    begin
      automatic QueueElem e = new;
      int randomize_result;
      repeat (8) begin
        QueueElem::q.delete();
        randomize_result = e.randomize();
        `checkd(randomize_result, 1);
        `checkd(QueueElem::q.size(), 3);
        foreach (QueueElem::q[i]) `checkd(QueueElem::q[i] < 10, 1);
      end
    end

    // Of two member objects
    begin
      automatic DynHolder h = new;
      int randomize_result;
      bit [7:0] sizes;
      sizes = 0;
      repeat (24) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(DynElem::d.size() >= 2 && DynElem::d.size() <= 4, 1);
        foreach (DynElem::d[i]) `checkd(DynElem::d[i] > 200, 1);
        sizes[DynElem::d.size()] = 1;
      end
      `checkd(sizes, 8'b11100);
    end

    // Reading the elements of an array another class sizes, sizing another
    begin
      automatic MixSizer ms = new;
      automatic MixHolder mh = new;
      int randomize_result;
      MixLeaf::q = '{8'd30, 8'd40};
      MixOther::r = '{};
      repeat (4) begin
        randomize_result = mh.randomize();
        `checkd(randomize_result, 1);
        `checkd(MixOther::r.size(), 4);
        `checkd(MixLeaf::q.size(), 2);
        foreach (MixLeaf::q[i]) `checkd(MixLeaf::q[i] < 20, 1);
      end
      randomize_result = ms.randomize();
      `checkd(randomize_result, 1);
      `checkd(MixLeaf::q.size(), 3);
    end

    // Constrained by the holder only, or by a base class of it
    begin
      automatic OwnSizer os = new;
      automatic OwnDerived od = new;
      int randomize_result;
      repeat (8) begin
        OwnItem::q = '{8'd50};
        randomize_result = os.randomize();
        `checkd(randomize_result, 1);
        `checkd(OwnItem::q.size(), 3);
        foreach (OwnItem::q[i]) `checkd(OwnItem::q[i] < 9, 1);
        OwnItem::q = '{8'd50};
        randomize_result = od.randomize();
        `checkd(randomize_result, 1);
        `checkd(OwnItem::q.size(), 2);
        foreach (OwnItem::q[i]) `checkd(OwnItem::q[i] > 240, 1);
      end
    end

    // A member of a member object constrained by the holder only
    begin
      automatic LeafHolder h = new;
      int randomize_result;
      for (int n = 0; n < 12; ++n) begin
        h.p0.n = n % 3;
        h.p1.n = n % 3;
        h.q0.n = n % 3;
        h.q1.n = n % 3;
        if (n % 2 == 0) randomize_result = h.randomize();
        else randomize_result = h.randomize() with {p0.leaf < 7'd45;};
        `checkd(randomize_result, 1);
        `checkd(h.p0.leaf, 27);
        `checkd(h.q0.leaf, 39);
        `checkd(p::E::bag.size(), 1 + n % 3);
        `checkd(p::E::dyn.size(), 6 - (1 + n % 3));
        `checkd(q::E::bag.size(), 2 + n % 3);
        `checkd(q::E::dyn.size(), 6 - (2 + n % 3));
        foreach (p::E::bag[i]) `checkd(p::E::bag[i], 7'(13 + i));
        foreach (q::E::dyn[i]) `checkd(q::E::dyn[i], 7'(71 + i));
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
