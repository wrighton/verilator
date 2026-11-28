// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Static members of other classes solved with an object are other variables than the statics
// of the same name of other classes, of classes of the same name of other packages, and the
// object's own variables

package P;
  class E;
    static rand bit [7:0] u;
    rand bit [7:0] r;
    constraint c {r == u;}
  endclass
endpackage

package Q;
  class E;
    static rand bit [7:0] u;
    rand bit [7:0] r;
    constraint c {r == u;}
  endclass
endpackage

// Classes of the same name of two packages
class PkgHolder;
  rand P::E a[2];
  rand Q::E b[2];
  constraint c {
    foreach (a[i]) a[i].r < 8'd200;
    foreach (b[i]) b[i].r < 8'd200;
  }
  function new;
    foreach (a[i]) a[i] = new;
    foreach (b[i]) b[i] = new;
  endfunction
endclass

// A variable of the object of the name of a static of the objects of its array
class UElem;
  static rand bit [7:0] u;
  rand bit [7:0] w;
endclass

class OwnHolder;
  rand bit [7:0] u;
  rand UElem a[2];
  constraint c {
    u < 8'd16;
    foreach (a[i]) a[i].u > 8'd200;
    foreach (a[i]) a[i].w < 8'd50;
  }
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Statics of the same name of two classes, constrained by their classes
class S1;
  static rand bit [7:0] s;
  rand bit [7:0] v;
  constraint c {s < 8'd10;}
endclass

class S2;
  static rand bit [7:0] s;
  rand bit [7:0] v;
  constraint c {s > 8'd200;}
endclass

// Of rand member objects
class MemberHolder;
  rand S1 m;
  rand S2 n;
  constraint c {
    m.v < 8'd100;
    n.v < 8'd100;
  }
  function new;
    m = new;
    n = new;
  endfunction
endclass

// Of the objects of rand handle arrays
class ArrayHolder;
  rand S1 a[2];
  rand S2 b[2];
  constraint c {
    foreach (a[i]) a[i].v < 8'd100;
    foreach (b[i]) b[i].v < 8'd100;
  }
  function new;
    foreach (a[i]) a[i] = new;
    foreach (b[i]) b[i] = new;
  endfunction
endclass

// Statics of the same name of two classes read by no constraint, and a variable of the object
// of that name
class G1;
  rand bit [7:0] v;
  static rand bit [7:0] u;
endclass

class G2;
  rand bit [7:0] v;
  static rand bit [7:0] u;
endclass

class UnreadHolder;
  rand G1 a[2];
  rand G2 b[2];
  rand bit [7:0] u;
  constraint c {
    foreach (a[i]) a[i].v < 8'd100;
    foreach (b[i]) b[i].v < 8'd100;
    u > 8'd250;
  }
  function new;
    foreach (a[i]) a[i] = new;
    foreach (b[i]) b[i] = new;
  endfunction
endclass

// Cyclic statics of the same name of two classes, and a cyclic variable of the object of that
// name
class C1;
  randc static bit [3:0] c;
  rand bit [3:0] v;
endclass

class C2;
  randc static bit [3:0] c;
  rand bit [3:0] v;
endclass

class RandcHolder;
  rand C1 a[1];
  rand C2 b[1];
  randc bit [3:0] c;
  constraint k {
    a[0].v < 4'd9;
    b[0].v < 4'd9;
  }
  function new;
    a[0] = new;
    b[0] = new;
  endfunction
endclass

// Enumerated statics of the same name of two classes
typedef enum bit [1:0] {
  RED,
  GREEN,
  BLUE
} color_t;

class N1;
  static rand color_t col;
  rand bit [3:0] v;
  constraint c {col == GREEN;}
endclass

class N2;
  static rand color_t col;
  rand bit [3:0] v;
  constraint c {col == BLUE;}
endclass

class EnumHolder;
  rand N1 a[2];
  rand N2 b[2];
  constraint c {
    foreach (a[i]) a[i].v < 4'd9;
    foreach (b[i]) b[i].v < 4'd9;
  }
  function new;
    foreach (a[i]) a[i] = new;
    foreach (b[i]) b[i] = new;
  endfunction
endclass

// A static of a base class of the object, also the class of the objects of its array: a
// variable of the object
class KElem;
  static rand bit [7:0] k;
  rand bit [7:0] w;
endclass

class KHolder extends KElem;
  rand KElem a[2];
  constraint c {
    k > 8'd100;
    foreach (a[i]) a[i].w < 8'd50;
  }
  function new;
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// A static of the same name of two classes ordered by solve-before: solved first, its value
// is 1 in about half of the calls
class B1;
  static rand bit s;
  rand bit [7:0] v;
  constraint c {
    s -> v == 8'd0;
    solve s before v;
  }
endclass

class B2;
  static rand bit s;
  rand bit [7:0] v;
  constraint c {!s;}
endclass

class OrderHolder;
  rand B1 m;
  rand B2 n;
  constraint c {
    m.v < 8'd200;
    n.v < 8'd200;
  }
  function new;
    m = new;
    n = new;
  endfunction
endclass

// Soft constraints on statics of the same name of two classes, one disabled inline
class W1;
  static rand bit [7:0] s;
endclass

class W2;
  static rand bit [7:0] s;
endclass

class SoftHolder;
  rand W1 m;
  rand W2 n;
  constraint c {
    soft W1::s == 8'd5;
    soft W2::s == 8'd7;
  }
  function new;
    m = new;
    n = new;
  endfunction
endclass

class SoftOff extends SoftHolder;
  constraint d {
    disable soft W1::s;
    W1::s == 8'd50;
  }
endclass

module t;
  initial begin
    // Classes of the same name of two packages
    begin
      automatic PkgHolder h = new;
      int randomize_result;
      int changes_p;
      int changes_q;
      bit [7:0] last_p;
      bit [7:0] last_q;
      P::E::u = 8'd5;
      Q::E::u = 8'd7;
      last_p = P::E::u;
      last_q = Q::E::u;
      changes_p = 0;
      changes_q = 0;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        foreach (h.a[i]) `checkd(h.a[i].r, P::E::u);
        foreach (h.b[i]) `checkd(h.b[i].r, Q::E::u);
        if (P::E::u != last_p) ++changes_p;
        if (Q::E::u != last_q) ++changes_q;
        last_p = P::E::u;
        last_q = Q::E::u;
      end
      `checkd(changes_p > 2, 1);
      `checkd(changes_q > 2, 1);
    end

    // A variable of the object of the name of a static of the objects of its array
    begin
      automatic OwnHolder h = new;
      int randomize_result;
      int changes_own;
      int changes_static;
      bit [7:0] last_own;
      bit [7:0] last_static;
      last_own = h.u;
      last_static = UElem::u;
      changes_own = 0;
      changes_static = 0;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(h.u < 16, 1);
        `checkd(UElem::u > 200, 1);
        if (h.u != last_own) ++changes_own;
        if (UElem::u != last_static) ++changes_static;
        last_own = h.u;
        last_static = UElem::u;
      end
      `checkd(changes_own > 2, 1);
      `checkd(changes_static > 2, 1);
    end

    // Of rand member objects
    begin
      automatic MemberHolder h = new;
      int randomize_result;
      int changes1;
      int changes2;
      bit [7:0] last1;
      bit [7:0] last2;
      last1 = S1::s;
      last2 = S2::s;
      changes1 = 0;
      changes2 = 0;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(S1::s < 10, 1);
        `checkd(S2::s > 200, 1);
        `checkd(h.m.v < 100, 1);
        `checkd(h.n.v < 100, 1);
        if (S1::s != last1) ++changes1;
        if (S2::s != last2) ++changes2;
        last1 = S1::s;
        last2 = S2::s;
      end
      `checkd(changes1 > 2, 1);
      `checkd(changes2 > 2, 1);
    end

    // Of the objects of rand handle arrays
    begin
      automatic ArrayHolder h = new;
      int randomize_result;
      int changes1;
      int changes2;
      bit [7:0] last1;
      bit [7:0] last2;
      last1 = S1::s;
      last2 = S2::s;
      changes1 = 0;
      changes2 = 0;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(S1::s < 10, 1);
        `checkd(S2::s > 200, 1);
        foreach (h.a[i]) `checkd(h.a[i].v < 100, 1);
        foreach (h.b[i]) `checkd(h.b[i].v < 100, 1);
        if (S1::s != last1) ++changes1;
        if (S2::s != last2) ++changes2;
        last1 = S1::s;
        last2 = S2::s;
      end
      `checkd(changes1 > 2, 1);
      `checkd(changes2 > 2, 1);
    end

    // Read by no constraint: randomized
    begin
      automatic UnreadHolder h = new;
      int randomize_result;
      int changes1;
      int changes2;
      bit [7:0] last1;
      bit [7:0] last2;
      last1 = G1::u;
      last2 = G2::u;
      changes1 = 0;
      changes2 = 0;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(h.u > 250, 1);
        if (G1::u != last1) ++changes1;
        if (G2::u != last2) ++changes2;
        last1 = G1::u;
        last2 = G2::u;
      end
      `checkd(changes1 > 2, 1);
      `checkd(changes2 > 2, 1);
    end

    // Each cyclic
    begin
      automatic RandcHolder h = new;
      int randomize_result;
      bit [15:0] seen1;
      bit [15:0] seen2;
      bit [15:0] seen_own;
      repeat (2) begin
        seen1 = 0;
        seen2 = 0;
        seen_own = 0;
        repeat (16) begin
          randomize_result = h.randomize();
          `checkd(randomize_result, 1);
          `checkd(seen1[C1::c], 0);
          `checkd(seen2[C2::c], 0);
          `checkd(seen_own[h.c], 0);
          seen1[C1::c] = 1;
          seen2[C2::c] = 1;
          seen_own[h.c] = 1;
        end
      end
    end

    // Enumerated
    begin
      automatic EnumHolder h = new;
      int randomize_result;
      repeat (8) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(N1::col, GREEN);
        `checkd(N2::col, BLUE);
      end
    end

    // Of a base class of the object
    begin
      automatic KHolder h = new;
      int randomize_result;
      int changes;
      bit [7:0] last;
      last = KElem::k;
      changes = 0;
      repeat (16) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(KElem::k > 100, 1);
        foreach (h.a[i]) `checkd(h.a[i].w < 50, 1);
        if (KElem::k != last) ++changes;
        last = KElem::k;
      end
      `checkd(changes > 2, 1);
    end

    // Ordered by solve-before
    begin
      automatic OrderHolder h = new;
      int randomize_result;
      int ones;
      ones = 0;
      repeat (100) begin
        randomize_result = h.randomize();
        `checkd(randomize_result, 1);
        `checkd(B2::s, 0);
        if (B1::s) begin
          ++ones;
          `checkd(h.m.v, 0);
        end
      end
      `checkd(ones > 20, 1);
    end

    // A disabled soft constraint of one, the other's kept
    begin
      automatic SoftHolder h = new;
      automatic SoftOff o = new;
      int randomize_result;
      repeat (4) begin
        randomize_result = o.randomize();
        `checkd(randomize_result, 1);
        `checkd(W1::s, 50);
        `checkd(W2::s, 7);
      end
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(W1::s, 5);
      `checkd(W2::s, 7);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
