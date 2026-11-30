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

// A static array of the class of a rand sub-object that is null: its constraints do not apply
// (IEEE 1800-2023 18.4), so the array is left as it is
class NullHolder;
  rand QueueElem m;
  rand bit [3:0] w;
  constraint k {w < 4'd5;}
endclass

class GuardHolder;
  rand QueueElem m;
  constraint k {if (m != null) QueueElem::q.size() == 3;}
endclass

// Sized under constraint ifs: a guard with other items before the size, in either order, an
// else branch, a condition on a value, and nested ifs. The array is resized only where the size
// is in force.
class SizeItem;
  static rand bit [7:0] q[$];
  rand bit [3:0] v;
endclass

class OrderGuard;
  rand SizeItem m;
  rand bit [3:0] w;
  constraint k {
    if (m != null) {
      w < 4'd5;
      SizeItem::q.size() == 4;
    }
  }
endclass

class OrderGuardRev;
  rand SizeItem m;
  rand bit [3:0] w;
  constraint k {
    if (m != null) {
      SizeItem::q.size() == 2;
      w < 4'd5;
    }
  }
endclass

class ElseGuard;
  rand SizeItem m;
  rand bit [3:0] w;
  constraint k {
    if (m == null) w == 4'd0;
    else SizeItem::q.size() == 5;
  }
endclass

class ValueGuard;
  rand SizeItem m;
  rand bit b;
  bit on;
  constraint k {
    b == on;
    if (b) SizeItem::q.size() == 6;
  }
  function new;
    m = new;
  endfunction
endclass

class NestedGuard;
  rand SizeItem m;
  rand bit b;
  bit on;
  constraint k {
    b == on;
    if (m != null) {
      if (b) SizeItem::q.size() == 7;
    }
  }
endclass

class ForeachGuard;
  rand SizeItem m;
  bit [1:0] d[2];
  constraint k {foreach (d[i]) if (m != null) SizeItem::q.size() == 3;}
endclass

class ModeGuard;
  rand SizeItem m;
  constraint k {SizeItem::q.size() == 4;}
  function new;
    m = new;
  endfunction
endclass

class MidGuard;
  rand SizeItem m;
  rand bit [3:0] w;
  constraint k {
    w < 4'd5;
    if (m != null) SizeItem::q.size() == 1;
    w != 4'd1;
  }
endclass

// Read in a foreach under conditions on its elements: in force for some element
class LoopGuard;
  rand SizeItem m[2];
  constraint k {foreach (m[i]) if (m[i] != null) SizeItem::q.size() == 5;}
endclass

class LoopValue;
  rand SizeItem m;
  rand bit [1:0] d[2];
  constraint k {
    d[1] == 2'd3;
    foreach (d[i]) if (d[i] == 2'd3) SizeItem::q.size() == 2;
  }
endclass

// Read in an implication, as its consequent or antecedent, and in a condition
class ImplGuard;
  rand SizeItem m;
  constraint k {(m != null -> SizeItem::q.size() == 6);}
endclass

class CondRead;
  rand SizeItem m;
  rand bit [3:0] w;
  constraint k {
    if (SizeItem::q.size() > 2) w == 4'd1;
    (SizeItem::q.size() > 3 -> w == 4'd2);
    w == 4'd0;
  }
  function new;
    m = new;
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

    // Of a null member object, also under a guard; then set
    begin
      automatic NullHolder h = new;
      automatic GuardHolder g = new;
      int randomize_result;
      QueueElem::q.delete();
      repeat (4) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(QueueElem::q.size(), 0);
        `checkd(h.w < 5, 1);
        randomize_result = g.randomize();
        `checkd(randomize_result, 1);
        `checkd(QueueElem::q.size(), 0);
      end
      h.m = new;
      g.m = new;
      repeat (4) begin
        QueueElem::q.delete();
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(QueueElem::q.size(), 3);
        QueueElem::q.delete();
        randomize_result = g.randomize();
        `checkd(randomize_result, 1);
        `checkd(QueueElem::q.size(), 3);
      end
    end

    // Under constraint ifs
    begin
      automatic OrderGuard og = new;
      automatic OrderGuardRev ogr = new;
      automatic ElseGuard eg = new;
      automatic ValueGuard vg = new;
      automatic NestedGuard ng = new;
      int randomize_result;
      SizeItem::q.delete();
      randomize_result = og.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 0);
      randomize_result = ogr.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 0);
      randomize_result = eg.randomize();
      `checkd(randomize_result, 1);
      `checkd(eg.w, 0);
      `checkd(SizeItem::q.size(), 0);
      og.m = new;
      ogr.m = new;
      eg.m = new;
      randomize_result = og.randomize();
      `checkd(randomize_result, 1);
      `checkd(og.w < 5, 1);
      `checkd(SizeItem::q.size(), 4);
      randomize_result = ogr.randomize();
      `checkd(randomize_result, 1);
      `checkd(ogr.w < 5, 1);
      `checkd(SizeItem::q.size(), 2);
      randomize_result = eg.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 5);
      // A false condition on a value leaves the array, a true one sizes it
      vg.on = 0;
      randomize_result = vg.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 5);
      vg.on = 1;
      randomize_result = vg.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 6);
      // Nested: null, then a false and a true inner condition
      ng.on = 1;
      randomize_result = ng.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 6);
      ng.m = new;
      ng.on = 0;
      randomize_result = ng.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 6);
      ng.on = 1;
      randomize_result = ng.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 7);
    end

    // In a foreach, switched off, and amid other items
    begin
      automatic ForeachGuard fg = new;
      automatic ModeGuard mg = new;
      automatic MidGuard dg = new;
      int randomize_result;
      SizeItem::q.delete();
      randomize_result = fg.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 0);
      randomize_result = dg.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 0);
      `checkd(dg.w < 5 && dg.w != 1, 1);
      fg.m = new;
      dg.m = new;
      randomize_result = fg.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 3);
      randomize_result = dg.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 1);
      randomize_result = mg.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 4);
      mg.k.constraint_mode(0);
      SizeItem::q.delete();
      randomize_result = mg.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 0);
    end

    // In a foreach, for some element
    begin
      automatic LoopGuard lg = new;
      automatic LoopValue lv = new;
      int randomize_result;
      SizeItem::q.delete();
      randomize_result = lg.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 0);
      lg.m[1] = new;
      randomize_result = lg.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 5);
      randomize_result = lv.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 2);
    end

    // In an implication, and in conditions
    begin
      automatic ImplGuard ig = new;
      automatic CondRead cr = new;
      int randomize_result;
      SizeItem::q.delete();
      randomize_result = ig.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 0);
      ig.m = new;
      randomize_result = ig.randomize();
      `checkd(randomize_result, 1);
      `checkd(SizeItem::q.size(), 6);
      // The size changes as the constraints need
      SizeItem::q = '{8'd1, 8'd2, 8'd3, 8'd4};
      randomize_result = cr.randomize();
      `checkd(randomize_result, 1);
      `checkd(cr.w, 0);
      `checkd(SizeItem::q.size() <= 2, 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
