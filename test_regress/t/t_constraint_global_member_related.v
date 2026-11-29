// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The constraints of a rand member object are solved with the object holding it, also when
// the member's class is one the holder's class extends, or is randomized alone before, with
// inline constraints or arguments, and they keep the member object's constraint modes

class Bar;
  rand bit [7:0] v;
  constraint c {v < 8'd10;}
endclass

class Qux extends Bar;
  rand Bar bar;
  constraint q {bar.v > 8'd2;}
  function new;
    bar = new;
  endfunction
endclass

class With;
  rand bit [7:0] r;
  rand bit [7:0] s;
  constraint c {r > 8'd5;}
endclass

class WithHolder;
  rand With m;
  constraint k {m.r < 8'd10;}
  function new;
    m = new;
  endfunction
endclass

class Elem;
  rand bit [7:0] x;
endclass

class Elems;
  rand Elem items[2];
  constraint c {items[1].x < 8'd10;}
  function new;
    foreach (items[i]) items[i] = new;
  endfunction
endclass

class ElemsHolder;
  rand Elems e;
  constraint c {e.items[0].x > 8'd50;}
  function new;
    e = new;
  endfunction
endclass

class Inner;
  rand bit [7:0] r;
  constraint c {r < 8'd10;}
endclass

class Mid;
  rand Inner in;
  function new;
    in = new;
  endfunction
endclass

class Outer;
  rand Mid mid;
  constraint k {mid.in.r > 8'd2;}
  function new;
    mid = new;
  endfunction
endclass

class Stat;
  rand bit [7:0] v;
  static constraint sc {v < 8'd10;}
endclass

class StatHolder;
  rand Stat st;
  constraint k {st.v > 8'd2;}
  function new;
    st = new;
  endfunction
endclass

typedef class B;
class A;
  rand bit [7:0] x;
  rand B b;
  constraint ca {x < 8'd10;}
endclass
class B;
  rand bit [7:0] y;
  rand A a;
  constraint cb {y < 8'd10;}
endclass
class Top;
  rand A a;
  constraint k {
    a.b.y > 8'd2;
    a.x > 8'd2;
  }
  function new;
    a = new;
    a.b = new;
    a.b.a = new;
  endfunction
endclass

module t;
  initial begin
    int ok;
    // A rand member of a class the holder extends, of a class randomized alone before
    begin
      automatic Bar b = new;
      automatic Qux h = new;
      automatic bit wide = 0;
      repeat (8) begin
        ok = b.randomize();
        `checkd(ok, 1);
        `checkd(b.v < 10, 1'b1);
        ok = h.randomize();
        `checkd(ok, 1);
        `checkd(h.v < 10, 1'b1);
        `checkd(h.bar.v > 2 && h.bar.v < 10, 1'b1);
      end
      // The member object's constraint mode, not the holder's (IEEE 1800-2023 18.9)
      h.bar.c.constraint_mode(0);
      repeat (32) begin
        ok = h.randomize();
        `checkd(ok, 1);
        `checkd(h.v < 10, 1'b1);
        `checkd(h.bar.v > 2, 1'b1);
        if (h.bar.v >= 10) wide = 1;
      end
      `checkd(wide, 1'b1);
      h.bar.c.constraint_mode(1);
      ok = h.randomize();
      `checkd(ok, 1);
      `checkd(h.bar.v > 2 && h.bar.v < 10, 1'b1);
    end
    // Randomized alone before with inline constraints
    begin
      automatic With w = new;
      automatic WithHolder h = new;
      repeat (8) begin
        ok = w.randomize() with {s < 8'd20;};
        `checkd(ok, 1);
        `checkd(w.r > 5 && w.s < 20, 1'b1);
        ok = h.randomize();
        `checkd(ok, 1);
        `checkd(h.m.r > 5 && h.m.r < 10, 1'b1);
      end
    end
    // Randomized alone with arguments, before and after the holder
    begin
      automatic Elems el = new;
      automatic ElemsHolder h = new;
      repeat (8) begin
        ok = el.randomize(items);
        `checkd(ok, 1);
        ok = h.randomize();
        `checkd(ok, 1);
        `checkd(h.e.items[1].x < 10 && h.e.items[0].x > 50, 1'b1);
        ok = el.randomize(items);
        `checkd(ok, 1);
      end
    end
    // The mode of a constraint of a member of a member object, and of a static constraint
    begin
      automatic Outer o = new;
      automatic StatHolder sh = new;
      automatic bit wide = 0;
      automatic bit swide = 0;
      o.mid.in.c.constraint_mode(0);
      sh.st.sc.constraint_mode(0);
      repeat (32) begin
        ok = o.randomize();
        `checkd(ok, 1);
        `checkd(o.mid.in.r > 2, 1'b1);
        if (o.mid.in.r >= 10) wide = 1;
        ok = sh.randomize();
        `checkd(ok, 1);
        `checkd(sh.st.v > 2, 1'b1);
        if (sh.st.v >= 10) swide = 1;
      end
      `checkd(wide, 1'b1);
      `checkd(swide, 1'b1);
      o.mid.in.c.constraint_mode(1);
      sh.st.sc.constraint_mode(1);
      repeat (8) begin
        ok = o.randomize();
        `checkd(ok, 1);
        `checkd(o.mid.in.r > 2 && o.mid.in.r < 10, 1'b1);
        ok = sh.randomize();
        `checkd(ok, 1);
        `checkd(sh.st.v > 2 && sh.st.v < 10, 1'b1);
      end
    end
    // Classes of rand members reaching each other, each randomized alone too
    begin
      automatic Top t0 = new;
      automatic B bb = new;
      automatic A aa = new;
      aa.b = new;
      aa.b.a = new;
      bb.a = new;
      bb.a.b = new;
      repeat (8) begin
        ok = bb.randomize();
        `checkd(ok, 1);
        `checkd(bb.y < 10 && bb.a.x < 10, 1'b1);
        ok = aa.randomize();
        `checkd(ok, 1);
        `checkd(aa.x < 10 && aa.b.y < 10, 1'b1);
        ok = t0.randomize();
        `checkd(ok, 1);
        `checkd(t0.a.x > 2 && t0.a.x < 10, 1'b1);
        `checkd(t0.a.b.y > 2 && t0.a.b.y < 10, 1'b1);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
