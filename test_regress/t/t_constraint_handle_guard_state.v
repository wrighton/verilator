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
    automatic Consequent cq = new;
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
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
