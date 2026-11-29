// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A state member read through a class handle is not read when the handle is null: a guard such
// as 'if (h != null)' keeps the read out, also of a guard condition, else it is an evaluation
// error that fails randomize() (IEEE 1800-2023 18.5.12)

class Item;
  rand bit [6:0] v;
endclass

// Guarded reads of the elements of state arrays of handles, some null
class Arrays;
  Item fixed[3];
  Item queue[$];
  rand bit [6:0] y;
  rand bit [6:0] z;
  constraint c_fixed {foreach (fixed[i]) if (fixed[i] != null) y > fixed[i].v;}
  constraint c_queue {foreach (queue[i]) if (queue[i] != null) z > queue[i].v;}
  function new();
    Item a = new;
    a.v = 7'd20;
    fixed[1] = a;
    queue.push_back(null);
    queue.push_back(a);
  endfunction
endclass

// A guarded read through a state handle
class Scalar;
  Item it;
  rand bit [6:0] y;
  constraint c_guarded {if (it != null) y > it.v;}
endclass

// Reads in guard conditions: through a null handle, kept out by an enclosing false guard
class Conditions;
  Item it;
  int mode;
  rand bit [6:0] y;
  rand bit [6:0] z;
  rand bit [6:0] w;
  rand bit [6:0] x;
  rand bit [6:0] v;
  constraint c_nested {if (it != null) {if (it.v > 3) y > 90;}}
  constraint c_mode {if (mode == 4) {if (it.v > 3) z > 90;}}
  constraint c_implication {(it != null) -> (it.v > 3 -> w > 90);}
  constraint c_and {if (it != null && it.v > 3) x > 90;}
  constraint c_cond {v > (it != null ? it.v : 7'd10);}
endclass

// An unguarded read in a guard condition
class UnguardedCondition;
  Item it;
  rand bit [6:0] y;
  constraint c_cond {if (it.v > 3) y > 90;}
endclass

// An unguarded read through a null state handle
class Unguarded;
  Item it;
  rand bit [6:0] y;
  constraint c_read {y > it.v;}
endclass

// A state implication as the antecedent of an implication
class Implied;
  Item a;
  Item b;
  rand bit [6:0] k;
  constraint c_implied {(a.v > 3 -> b.v > 3) -> k == 1;}
endclass

// And a chain of them
class ImpliedChain;
  Item h0;
  Item h1;
  Item h2;
  Item h3;
  rand bit [6:0] k;
  constraint c_chain {(((h0.v > 3 -> h1.v > 3) -> h2.v > 3) -> h3.v > 3) -> k == 1;}
endclass

// A state condition guarding constraints both ways
class BothWays;
  Item a;
  Item b;
  Item c;
  rand bit [6:0] k;
  constraint c_true {(a.v > 3 && (b.v > 3 || c.v > 3)) -> k == 1;}
  constraint c_false {!(a.v > 3 && (b.v > 3 || c.v > 3)) -> k == 2;}
endclass

// A null handle a state value reads only where an implication does not decide it
class Unreached;
  Item h0;
  Item h3;
  Item h4;
  Item h5;
  rand bit [6:0] k;
  constraint c_value {
    k == ((h5.v > 3 && (h0.v > 3 -> ((h5.v > 3 ? h4.v > 3 : h3.v > 3) == (h3.v > 3 && h0.v > 3))))
          ? 1 : 2);
  }
endclass

// A state value of a '?:' whose condition decides whether its own operands are evaluated
class Selected;
  Item a;
  Item b;
  Item c;
  rand bit [6:0] k;
  constraint c_value {k == ((a.v > 3 && b.v > 3) ? c.v : 7'd2);}
endclass

// The operands of the logical operators of a guard are evaluated in any order: FALSE decides
// a '&&', TRUE a '||', else ERROR makes it ERROR (IEEE 1800-2023 18.5.12)
class GuardAnd;
  Item a;
  Item b;
  rand bit [6:0] k;
  constraint c_and {if (a.v > 3 && b.v > 3) k == 1;}
  constraint c_reversed {if (b.v > 3 && a.v > 3) k == 1;}
endclass
class GuardOr;
  Item a;
  Item b;
  rand bit [6:0] k;
  constraint c_or {(a.v > 3 || b.v > 3) -> k == 1;}
  constraint c_reversed {(b.v > 3 || a.v > 3) -> k == 1;}
endclass
class GuardNot;
  Item a;
  rand bit [6:0] k;
  constraint c_not {!(a.v > 3) -> k == 1;}
endclass

// As are those of a guard of a state implication, and of a negated or implied guard reading
// random variables
class GuardForms;
  Item a;
  Item b;
  Item c;
  rand bit [6:0] k;
  rand int x, y;
  constraint c_state {(a.v > 3 && b.v > 3) -> c.v > 3;}
  constraint c_not {!(x < y || a.v > 3 || b.v == 5) -> k == 2;}
  constraint c_implied {((x < y) -> (a.v > 3 || b.v == 5)) -> x + y == 7;}
endclass

// As are those of an if-else condition, the guard selecting its branch, while a '?:' of a value
// evaluates its operands in order
class GuardIfElse;
  Item a;
  Item b;
  rand bit [6:0] k;
  rand bit [6:0] m;
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_and {if (a.v > 3 && b.v > 3) k == 1; else k == 2;}
  constraint c_or {if (a.v > 3 || b.v > 3) m == 1; else m == 2;}
  constraint c_value {x == ((a.v > 3 && b.v > 3) ? y : 7'd2);}
endclass

// A warning names the read that finds its handle null, not the first read through a handle
class Several;
  Item first;
  Item second;
  rand bit [6:0] k;
  rand bit [6:0] m;
  constraint c_chain {k == ((first.v > 3 && second.v > 3) ? 1 : 2);}
  constraint c_arm {m == (first.v > 3 ? second.v : 7'd1);}
endclass

// A state operand of a guard reading random variables decides it also for the state operands
// of its random operands
class Nested;
  Item a;
  Item b;
  Item c;
  Item d;
  rand int x, y;
  rand bit [6:0] k;
  rand bit [6:0] m;
  rand bit [6:0] n;
  constraint c_and {((x < y || a.v > 3 || b.v > 3) && c.v > 3) -> k == 1;}
  constraint c_or {((x < y && a.v > 3 && b.v > 3) || c.v > 3) -> m == 1;}
  constraint c_deep {(((x < y || a.v > 3 || b.v > 3) && d.v > 3) || c.v > 3) -> n == 1;}
  constraint c_if {if ((x < y || a.v > 3 || b.v > 3) && c.v > 3) k == 2; else k == 3;}
endclass

// As does a random operand its own state operand decides, also through '!'
class Decided;
  Item a;
  Item b;
  rand bit r;
  rand bit s;
  rand bit [6:0] k;
  rand bit [6:0] m;
  rand bit [6:0] n;
  rand bit [6:0] p;
  constraint c_up {((a.v > 3 && (r || a.v > 3)) || b.v > 3) -> k == 1;}
  constraint c_not {(!(r || a.v > 3) && b.v > 3) -> m == 1;}
  constraint c_two {(!(r || s || a.v > 3) && b.v > 3) -> n == 1;}
  constraint c_implied {((r -> a.v > 3) || b.v > 3) -> p == 1;}
endclass

// Guards checked by statements, guarding several reads of members through class handles
class Consequent;
  Item a;
  Item b;
  Item c;
  Item d;
  rand bit [6:0] x;
  rand bit [6:0] y;
  constraint c_tables {((a.v > 3 || b.v > 3) && c.v > 3) -> (x == c.v && y == d.v);}
  constraint c_alternating {
    (((a.v > 3 && b.v > 3) || c.v > 3) && d.v > 3) -> (x == c.v && y == d.v);
  }
endclass

// A warning names a read through a struct by its path, an element of an array of them included
typedef struct {Item h;} holder_t;
class InStruct;
  holder_t s[2];
  holder_t one;
  bit sel;
  rand bit [6:0] k;
  rand bit [6:0] m;
  constraint c_arr {if ((sel == 0) ? s[0].h.v > 3 : s[1].h.v > 3) k == 1; else k == 2;}
  constraint c_one {one.h.v > 3 -> m == 1;}
endclass

// A warning names an element by its declared address (IEEE 1800-2023 7.4.2)
class InRanges;
  holder_t dsc[5:3];
  holder_t asc[3:5];
  holder_t neg[-1:1];
  holder_t grid[2:1][7:6];
  int idx;
  rand bit [6:0] m;
  constraint c_dsc {dsc[idx].h.v > 3 -> m == 1;}
  constraint c_asc {asc[4].h.v > 3 -> m == 1;}
  constraint c_neg {neg[-1].h.v > 3 -> m == 1;}
  constraint c_grid {grid[1][7].h.v > 3 -> m == 1;}
endclass

// Examples 1 to 3 of IEEE 1800-2023 18.5.12
class D;
  int x;
endclass
class Example1;
  rand int x, y;
  D a, b;
  constraint c1 {(x < y || a.x > b.x || a.x == 5) -> x + y == 10;}
endclass
class Example2;
  rand int x, y;
  D a, b;
  constraint c1 {(x < y && a.x > b.x && a.x == 5) -> x + y == 10;}
endclass
class Example3;
  rand int x, y;
  D a, b;
  constraint c1 {(x < y && (a.x > b.x || a.x == 5)) -> x + y == 10;}
endclass

module t;
  initial begin
    automatic Arrays a = new;
    automatic Scalar s = new;
    automatic Unguarded u = new;
    automatic Conditions cn = new;
    automatic UnguardedCondition uc = new;
    automatic Implied im = new;
    automatic ImpliedChain ic = new;
    automatic BothWays bw = new;
    automatic Unreached ur = new;
    automatic Selected sl = new;
    automatic GuardAnd ga = new;
    automatic GuardOr go = new;
    automatic GuardNot gn = new;
    automatic GuardForms gf = new;
    automatic GuardIfElse gi = new;
    automatic Several sv = new;
    automatic Nested ne = new;
    automatic Decided de = new;
    automatic Consequent cq = new;
    automatic InStruct is = new;
    automatic InRanges ir = new;
    automatic Example1 e1 = new;
    automatic Example2 e2 = new;
    automatic Example3 e3 = new;
    automatic int randomize_result;
    repeat (5) begin
      randomize_result = a.randomize();
      `checkd(randomize_result, 1);
      `checkd(a.y > 7'd20, 1'b1);
      `checkd(a.z > 7'd20, 1'b1);
      randomize_result = s.randomize();
      `checkd(randomize_result, 1);
    end
    s.it = new;
    s.it.v = 7'd50;
    randomize_result = s.randomize();
    `checkd(randomize_result, 1);
    `checkd(s.y > 7'd50, 1'b1);
    repeat (5) begin
      randomize_result = cn.randomize();
      `checkd(randomize_result, 1);
      `checkd(cn.v > 7'd10, 1'b1);
    end
    cn.it = new;
    cn.it.v = 7'd5;
    cn.mode = 4;
    randomize_result = cn.randomize();
    `checkd(randomize_result, 1);
    `checkd(cn.y > 7'd90, 1'b1);
    `checkd(cn.z > 7'd90, 1'b1);
    `checkd(cn.w > 7'd90, 1'b1);
    `checkd(cn.x > 7'd90, 1'b1);
    `checkd(cn.v > 7'd5, 1'b1);
    randomize_result = uc.randomize();
    `checkd(randomize_result, 0);
    uc.it = new;
    uc.it.v = 7'd5;
    randomize_result = uc.randomize();
    `checkd(randomize_result, 1);
    `checkd(uc.y > 7'd90, 1'b1);
    randomize_result = u.randomize();
    `checkd(randomize_result, 0);
    u.it = new;
    u.it.v = 7'd60;
    randomize_result = u.randomize();
    `checkd(randomize_result, 1);
    `checkd(u.y > 7'd60, 1'b1);
    im.a = new;
    im.b = new;
    im.a.v = 7'd5;
    im.b.v = 7'd5;
    randomize_result = im.randomize();
    `checkd(randomize_result, 1);
    `checkd(im.k, 7'd1);
    im.a.v = 7'd2;
    im.b = null;
    randomize_result = im.randomize();
    `checkd(randomize_result, 1);
    `checkd(im.k, 7'd1);
    im.a = null;
    im.k = 7'd9;
    randomize_result = im.randomize();
    `checkd(randomize_result, 0);
    `checkd(im.k, 7'd9);
    ic.h0 = new;
    ic.h1 = new;
    ic.h2 = new;
    ic.h3 = new;
    ic.h0.v = 7'd5;
    ic.h1.v = 7'd5;
    ic.h2.v = 7'd5;
    ic.h3.v = 7'd5;
    randomize_result = ic.randomize();
    `checkd(randomize_result, 1);
    `checkd(ic.k, 7'd1);
    bw.a = new;
    bw.b = new;
    bw.c = new;
    bw.a.v = 7'd5;
    bw.c.v = 7'd5;
    randomize_result = bw.randomize();
    `checkd(randomize_result, 1);
    `checkd(bw.k, 7'd1);
    bw.c.v = 7'd2;
    randomize_result = bw.randomize();
    `checkd(randomize_result, 1);
    `checkd(bw.k, 7'd2);
    ur.h0 = new;
    ur.h3 = new;
    ur.h5 = new;
    ur.h0.v = 7'd2;
    ur.h3.v = 7'd5;
    ur.h5.v = 7'd5;
    randomize_result = ur.randomize();
    `checkd(randomize_result, 1);
    `checkd(ur.k, 7'd1);
    // Test: a '?:' condition deciding its own reads
    sl.a = new;
    sl.a.v = 7'd2;
    randomize_result = sl.randomize();
    `checkd(randomize_result, 1);
    `checkd(sl.k, 7'd2);
    sl.a.v = 7'd5;
    sl.b = new;
    sl.b.v = 7'd5;
    randomize_result = sl.randomize();
    `checkd(randomize_result, 0);
    sl.c = new;
    sl.c.v = 7'd9;
    randomize_result = sl.randomize();
    `checkd(randomize_result, 1);
    `checkd(sl.k, 7'd9);
    // Test: ERROR && FALSE, FALSE && ERROR are FALSE
    ga.b = new;
    ga.b.v = 7'd2;
    randomize_result = ga.randomize();
    `checkd(randomize_result, 1);
    // Test: ERROR || TRUE, TRUE || ERROR are TRUE
    go.b = new;
    go.b.v = 7'd5;
    randomize_result = go.randomize();
    `checkd(randomize_result, 1);
    `checkd(go.k, 7'd1);
    // Test: ERROR && TRUE, ERROR || FALSE, !ERROR are ERROR
    ga.b.v = 7'd5;
    randomize_result = ga.randomize();
    `checkd(randomize_result, 0);
    go.b.v = 7'd2;
    randomize_result = go.randomize();
    `checkd(randomize_result, 0);
    randomize_result = gn.randomize();
    `checkd(randomize_result, 0);
    // Test: the guards of a state implication, and negated or implied guards
    gf.b = new;
    gf.b.v = 7'd5;
    gf.c = new;
    randomize_result = gf.randomize();
    `checkd(randomize_result, 0);
    gf.b.v = 7'd2;
    gf.c = null;
    randomize_result = gf.randomize();
    `checkd(randomize_result, 0);
    gf.a = new;
    gf.a.v = 7'd5;
    gf.c = new;
    gf.c.v = 7'd5;
    randomize_result = gf.randomize();
    `checkd(randomize_result, 1);
    `checkd(gf.x + gf.y, 7);
    // Test: if-else conditions as guards, and a '?:' of a value evaluated in order
    gi.b = new;
    gi.b.v = 7'd2;
    gi.c_or.constraint_mode(0);
    gi.c_value.constraint_mode(0);
    randomize_result = gi.randomize();
    `checkd(randomize_result, 1);
    `checkd(gi.k, 7'd2);
    gi.c_value.constraint_mode(1);
    randomize_result = gi.randomize();
    `checkd(randomize_result, 0);
    gi.c_value.constraint_mode(0);
    gi.b.v = 7'd5;
    randomize_result = gi.randomize();
    `checkd(randomize_result, 0);
    gi.c_and.constraint_mode(0);
    gi.c_or.constraint_mode(1);
    randomize_result = gi.randomize();
    `checkd(randomize_result, 1);
    `checkd(gi.m, 7'd1);
    gi.b.v = 7'd2;
    randomize_result = gi.randomize();
    `checkd(randomize_result, 0);
    // Test: the warnings name 'second.v', the read finding its handle null
    sv.first = new;
    sv.first.v = 7'd5;
    sv.k = 7'd9;
    randomize_result = sv.randomize();
    `checkd(randomize_result, 0);
    `checkd(sv.k, 7'd9);
    sv.second = new;
    sv.second.v = 7'd4;
    randomize_result = sv.randomize();
    `checkd(randomize_result, 1);
    `checkd(sv.k, 7'd1);
    `checkd(sv.m, 7'd4);
    // Test: nested state operands decided by state operands of enclosing chains
    ne.c = new;
    ne.d = new;
    ne.d.v = 7'd5;
    ne.c.v = 7'd2;
    ne.c_or.constraint_mode(0);
    ne.c_deep.constraint_mode(0);
    ne.c_if.constraint_mode(0);
    randomize_result = ne.randomize();
    `checkd(randomize_result, 1);
    ne.c.v = 7'd5;
    randomize_result = ne.randomize();
    `checkd(randomize_result, 0);
    ne.c_and.constraint_mode(0);
    ne.c_or.constraint_mode(1);
    randomize_result = ne.randomize();
    `checkd(randomize_result, 1);
    `checkd(ne.m, 7'd1);
    ne.c.v = 7'd2;
    randomize_result = ne.randomize();
    `checkd(randomize_result, 0);
    ne.c_or.constraint_mode(0);
    ne.c_deep.constraint_mode(1);
    ne.c.v = 7'd5;
    randomize_result = ne.randomize();
    `checkd(randomize_result, 1);
    `checkd(ne.n, 7'd1);
    ne.c.v = 7'd2;
    randomize_result = ne.randomize();
    `checkd(randomize_result, 0);
    ne.d.v = 7'd1;
    randomize_result = ne.randomize();
    `checkd(randomize_result, 1);
    ne.c_deep.constraint_mode(0);
    ne.c_if.constraint_mode(1);
    randomize_result = ne.randomize();
    `checkd(randomize_result, 1);
    `checkd(ne.k, 7'd3);
    ne.c.v = 7'd5;
    randomize_result = ne.randomize();
    `checkd(randomize_result, 0);
    // Test: random operands decided by their own state operands
    de.a = new;
    de.a.v = 7'd5;
    randomize_result = de.randomize();
    `checkd(randomize_result, 1);
    `checkd(de.k, 7'd1);
    `checkd(de.p, 7'd1);
    de.a.v = 7'd2;
    randomize_result = de.randomize();
    `checkd(randomize_result, 0);
    // Test: consequents of guards checked by statements
    cq.a = new;
    cq.b = new;
    cq.c = new;
    cq.d = new;
    cq.a.v = 7'd5;
    cq.b.v = 7'd5;
    cq.c.v = 7'd5;
    cq.d.v = 7'd6;
    randomize_result = cq.randomize();
    `checkd(randomize_result, 1);
    `checkd(cq.x, 7'd5);
    `checkd(cq.y, 7'd6);
    // Test: the warnings name 's[1].h.v' and 'one.h.v'
    is.s[0].h = new;
    is.sel = 1'b1;
    is.k = 7'd9;
    is.c_one.constraint_mode(0);
    randomize_result = is.randomize();
    `checkd(randomize_result, 0);
    `checkd(is.k, 7'd9);
    is.c_arr.constraint_mode(0);
    is.c_one.constraint_mode(1);
    randomize_result = is.randomize();
    `checkd(randomize_result, 0);
    // Test: the warnings name 'dsc[4].h.v', 'asc[4].h.v', 'neg[-1].h.v' and 'grid[1][7].h.v'
    ir.idx = 4;
    randomize_result = ir.randomize();
    `checkd(randomize_result, 0);
    ir.c_dsc.constraint_mode(0);
    randomize_result = ir.randomize();
    `checkd(randomize_result, 0);
    ir.c_asc.constraint_mode(0);
    randomize_result = ir.randomize();
    `checkd(randomize_result, 0);
    ir.c_neg.constraint_mode(0);
    randomize_result = ir.randomize();
    `checkd(randomize_result, 0);
    // Test: Example 1, cases 1 to 3
    e1.a = new;
    e1.a.x = 5;
    randomize_result = e1.randomize();
    `checkd(randomize_result, 1);
    `checkd(e1.x + e1.y, 10);
    e1.a = null;
    randomize_result = e1.randomize();
    `checkd(randomize_result, 0);
    e1.a = new;
    e1.b = new;
    e1.a.x = 10;
    e1.b.x = 20;
    randomize_result = e1.randomize();
    `checkd(randomize_result, 1);
    `checkd(e1.x >= e1.y || e1.x + e1.y == 10, 1'b1);
    // Test: Example 2, cases 1 to 3
    e2.a = new;
    e2.a.x = 6;
    randomize_result = e2.randomize();
    `checkd(randomize_result, 1);
    e2.a = null;
    randomize_result = e2.randomize();
    `checkd(randomize_result, 0);
    e2.a = new;
    e2.b = new;
    e2.a.x = 5;
    e2.b.x = 2;
    randomize_result = e2.randomize();
    `checkd(randomize_result, 1);
    `checkd(e2.x >= e2.y || e2.x + e2.y == 10, 1'b1);
    // Test: Example 3, cases 1 to 4
    e3.a = new;
    e3.a.x = 5;
    randomize_result = e3.randomize();
    `checkd(randomize_result, 1);
    `checkd(e3.x >= e3.y || e3.x + e3.y == 10, 1'b1);
    e3.a.x = 8;
    randomize_result = e3.randomize();
    `checkd(randomize_result, 0);
    e3.a = null;
    randomize_result = e3.randomize();
    `checkd(randomize_result, 0);
    e3.a = new;
    e3.b = new;
    e3.a.x = 5;
    e3.b.x = 2;
    randomize_result = e3.randomize();
    `checkd(randomize_result, 1);
    `checkd(e3.x >= e3.y || e3.x + e3.y == 10, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
