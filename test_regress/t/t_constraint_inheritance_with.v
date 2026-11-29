// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2024 Antmicro
// SPDX-License-Identifier: CC0-1.0

`define check_rand(cl, field, constr, cond) \
begin \
   automatic longint prev_result; \
   automatic int ok; \
   if (!bit'(cl.randomize() with { constr; })) $stop; \
   prev_result = longint'(field); \
   if (!(cond)) $stop; \
   repeat(9) begin \
      longint result; \
      if (!bit'(cl.randomize() with { constr; })) $stop; \
      result = longint'(field); \
      if (!(cond)) $stop; \
      if (result != prev_result) ok = 1; \
      prev_result = result; \
   end \
   if (ok != 1) $stop; \
end

typedef class C;

class D extends C;
  rand int z;
  constraint x_lt_y { x < y; }
endclass

class A;
  rand int x;
endclass

class B extends A;
  constraint x_gt_0 { x > 0; }
endclass

class C extends B;
  rand int y;
endclass

class E extends C;
  constraint x_gt_y { x > y; }
endclass

typedef struct {
  rand bit [6:0] lo;
  rand bit [6:0] hi;
} pair_t;

class Item;
  rand bit [6:0] v;
endclass

// Struct members and members of an object, constrained in a class extending another
class F extends A;
  rand pair_t p;
  rand Item it;
  constraint p_ordered { p.lo < p.hi; p.hi < 7'd20; }
  constraint it_v { it.v == p.lo + 7'd3; }
  function new();
    it = new;
  endfunction
endclass

// Constraining the members of a class it extends
class G extends F;
  constraint g_lo { p.lo > 7'd5; }
endclass

module t;
  initial begin
    automatic B b = new;
    automatic C c = new;
    automatic D d = new;
    automatic E e = new;
    automatic A a = b;
    automatic F f = new;
    automatic G g = new;
    automatic A af = f;
    automatic A ag = g;
    `check_rand(a, a.x, x < 10, a.x > 0 && a.x < 10);
    `check_rand(c, c.x, x < 100, c.x > 0 && c.x < 100);
    `check_rand(c, c.y, x == 5, c.x == 5);
    `check_rand(d, d.x, z > x && z < y, d.x > 0 && d.x < d.y);
    `check_rand(d, d.y, z > x && z < y, d.x > 0 && d.x < d.y);
    `check_rand(e, e.x, x inside {[10:20]}, e.x inside {[10:20]} && e.x > e.y);
    `check_rand(e, e.y, x inside {[10:20]}, e.x inside {[10:20]} && e.x > e.y);
    `check_rand(af, f.p.lo, x < 10,
                f.x < 10 && f.p.lo < f.p.hi && f.p.hi < 20 && f.it.v == f.p.lo + 3);
    `check_rand(ag, g.p.lo, x < 10,
                g.p.lo > 5 && g.p.lo < g.p.hi && g.p.hi < 20 && g.it.v == g.p.lo + 3);
    `check_rand(f, f.p.lo, x < 10,
                f.x < 10 && f.p.lo < f.p.hi && f.p.hi < 20 && f.it.v == f.p.lo + 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
