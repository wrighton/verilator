// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// A random variable a constraint equates to a function of others takes the values of the
// solutions drawn evenly (IEEE 1800-2023 18.5.9): x == a * b of 7 bits is odd for a quarter of
// the pairs, 100 of 400 draws. A variable a dist draws, variables defining each other in a
// cycle, also through a variable equal to one, a variable read through a handle that may hold
// the object, or one defined by a soft constraint, take many of their values, and a randc
// variable equal to one defined still draws its cycle. A function call reading x defines
// nothing, and a variable solved before those that define it is drawn first.

class Prod;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] x;
  constraint c {x == a * b;}
endclass

class Free;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] x;
endclass

// Equal to x, either side
class Chain;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] x;
  rand bit [6:0] copy;
  rand bit [6:0] same;
  constraint c {
    copy == x;
    x == a * b && x == same;
  }
endclass

typedef struct packed {bit [6:0] m;} member_t;

class Member;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] x;
  rand member_t s;
  constraint c {
    x == a * b;
    x == s.m;
  }
endclass

class Randc;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] x;
  randc bit [6:0] r;
  constraint c {
    x == r;
    x == a * b;
  }
endclass

class Masked;
  rand bit [6:0] a;
  rand bit [6:0] x;
  constraint c {x == (x & a);}
endclass

class Soft;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] x;
  constraint c {
    soft x == a * b;
    x != 7'(a * b);
  }
endclass

// x drawn by the weights of its dist: below 64 for three quarters of the draws, never 127
class Drawn;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] x;
  constraint c {
    x == a * b;
    x dist {[0 : 63] :/ 3, [64 : 126] :/ 1, 127 := 0};
  }
endclass

// Merged into the solve of the object holding it, as its class can hold its own
class Holder;
  rand Prod p;
  rand Holder next;
  constraint c {p.a > 3;}
  function new;
    p = new;
  endfunction
endclass

class Cycle2;
  rand bit [6:0] x;
  rand bit [6:0] y;
  rand bit [6:0] c;
  rand bit [6:0] d;
  constraint k {
    x == y * c;
    y == x * d;
  }
endclass

class Cycle3;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] x;
  constraint p {
    x == a * b;
    a == b * x;
    b == x * a;
  }
  constraint r {
    a inside {0, 1};
    b inside {0, 1};
    x inside {0, 1};
  }
endclass

// x defined through copy, which equals it: a cycle, so a must be 0 and x is free
class AliasCycle;
  rand bit [6:0] a;
  rand bit [6:0] x;
  rand bit [6:0] copy;
  constraint c {
    x == copy + a;
    copy == x;
  }
endclass

// x solved before a and b: drawn first, over the values it can take, odd for half the draws
class Inverse;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] x;
  constraint c {
    x == a * b;
    solve x before a, b;
  }
endclass

// The definition switched off and on again, another constraint reading x, so it is solved
class Toggled;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] x;
  constraint c_def {x == a * b;}
  constraint c_other {x != 7'd3;}
endclass

// x defined by a sum of an array the solve sizes: the constraint holds only while the array
// keeps its size, so it is not marked
class GatedSum;
  rand bit [6:0] a;
  rand bit [6:0] x;
  rand bit [6:0] q[];
  constraint c {
    q.size() inside {[1 : 3]};
    x == a * q.sum() with (7'(item));
  }
endclass

// x equal to a function of a, which reads x: not a definition
class FuncDef;
  rand bit [6:0] a;
  rand bit [6:0] x;
  function bit [6:0] mask(bit [6:0] v);
    return v & x;
  endfunction
  constraint c {x == mask(a);}
endclass

// A peer holding the object itself defines x by x
class Leaf;
  rand bit [6:0] x;
  Leaf peer;
  constraint c {x == (peer.x & 7'h7f);}
endclass

// The peer holding the object itself, y is defined by x, which reads y through the peer: a
// cycle, so y takes many values
class HandleCycle;
  rand bit [6:0] x;
  rand bit [6:0] y;
  rand bit [6:0] live;
  HandleCycle peer;
  constraint c {
    x == (peer.y ^ live);
    y == (x ^ live);
  }
endclass

// a drawn before x and b
class Ordered;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] x;
  constraint c {
    x == a * b;
    solve a before x;
  }
endclass

module t;
  task automatic prod;
    automatic int randomize_result;
    automatic int odd = 0;
    repeat (400) begin
      automatic Prod p = new;
      randomize_result = p.randomize();
      `checkd(randomize_result, 1);
      `checkd(p.x, 7'(p.a * p.b));
      if (p.x[0]) ++odd;
    end
    `check_range(odd, 60, 140);
  endtask

  task automatic free;
    automatic int randomize_result;
    automatic int odd = 0;
    repeat (400) begin
      automatic Free f = new;
      randomize_result = f.randomize() with {x == a * b;};
      `checkd(randomize_result, 1);
      `checkd(f.x, 7'(f.a * f.b));
      if (f.x[0]) ++odd;
    end
    `check_range(odd, 60, 140);
  endtask

  task automatic chain;
    automatic int randomize_result;
    automatic int odd = 0;
    repeat (400) begin
      automatic Chain ch = new;
      randomize_result = ch.randomize();
      `checkd(randomize_result, 1);
      `checkd(ch.copy, 7'(ch.a * ch.b));
      `checkd(ch.same, ch.x);
      if (ch.copy[0]) ++odd;
    end
    `check_range(odd, 60, 140);
  endtask

  task automatic member;
    automatic int randomize_result;
    repeat (100) begin
      automatic Member m = new;
      randomize_result = m.randomize();
      `checkd(randomize_result, 1);
      `checkd(m.s.m, 7'(m.a * m.b));
    end
  endtask

  task automatic randc_draws;
    automatic int randomize_result;
    automatic int odd = 0;
    automatic int seen[int];
    automatic Randc kept = new;
    repeat (400) begin
      automatic Randc rc = new;
      randomize_result = rc.randomize();
      `checkd(randomize_result, 1);
      `checkd(rc.r, 7'(rc.a * rc.b));
      if (rc.r[0]) ++odd;
    end
    `check_range(odd, 140, 260);
    // One object: its cycle of r, each value once
    repeat (128) begin
      randomize_result = kept.randomize();
      `checkd(randomize_result, 1);
      `checkd(kept.r, 7'(kept.a * kept.b));
      `checkd(seen.exists(int'(kept.r)), 0);
      seen[int'(kept.r)] = 1;
    end
  endtask

  task automatic masked;
    automatic int randomize_result;
    automatic int seen[int];
    repeat (200) begin
      automatic Masked ms = new;
      randomize_result = ms.randomize();
      `checkd(randomize_result, 1);
      `checkd(ms.x & ~ms.a, 0);
      seen[int'(ms.x)] = 1;
    end
    `check_range(seen.num(), 33, 128);
  endtask

  task automatic soft_def;
    automatic int randomize_result;
    automatic int seen[int];
    repeat (200) begin
      automatic Soft so = new;
      randomize_result = so.randomize();
      `checkd(randomize_result, 1);
      seen[int'(so.x)] = 1;
    end
    `check_range(seen.num(), 33, 128);
  endtask

  task automatic drawn;
    automatic int randomize_result;
    automatic int low = 0;
    repeat (400) begin
      automatic Drawn dr = new;
      randomize_result = dr.randomize();
      `checkd(randomize_result, 1);
      `checkd(dr.x, 7'(dr.a * dr.b));
      `checkd(dr.x != 7'd127, 1'b1);
      if (dr.x < 64) ++low;
    end
    `check_range(low, 250, 350);
  endtask

  task automatic holder;
    automatic int randomize_result;
    automatic int odd = 0;
    repeat (400) begin
      automatic Holder h = new;
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(h.p.x, 7'(h.p.a * h.p.b));
      if (h.p.x[0]) ++odd;
    end
    `check_range(odd, 60, 140);
  endtask

  task automatic cycle2;
    automatic int randomize_result;
    automatic int seen[int];
    automatic int zero = 0;
    repeat (200) begin
      automatic Cycle2 cy = new;
      randomize_result = cy.randomize();
      `checkd(randomize_result, 1);
      `checkd(cy.x, 7'(cy.y * cy.c));
      `checkd(cy.y, 7'(cy.x * cy.d));
      seen[int'(cy.x)] = 1;
      if (cy.x == 0) ++zero;
    end
    `check_range(seen.num(), 17, 128);
    `check_range(zero, 0, 180);
  endtask

  task automatic cycle3;
    automatic int randomize_result;
    automatic int ones = 0;
    repeat (100) begin
      automatic Cycle3 cy = new;
      randomize_result = cy.randomize();
      `checkd(randomize_result, 1);
      `checkd(cy.x == cy.a && cy.a == cy.b, 1);
      if (cy.x == 1) ++ones;
    end
    `check_range(ones, 11, 89);
  endtask

  task automatic alias_cycle;
    automatic int randomize_result;
    automatic int seen[int];
    repeat (200) begin
      automatic AliasCycle ac = new;
      randomize_result = ac.randomize();
      `checkd(randomize_result, 1);
      `checkd(ac.a, 0);
      `checkd(ac.copy, ac.x);
      seen[int'(ac.x)] = 1;
    end
    `check_range(seen.num(), 33, 128);
  endtask

  task automatic func_def;
    automatic int randomize_result;
    automatic int seen[int];
    repeat (50) begin
      automatic FuncDef fd = new;
      fd.x = 7'h7f;
      randomize_result = fd.randomize();
      `checkd(randomize_result, 1);
      seen[int'(fd.x)] = 1;
    end
    `check_range(seen.num(), 20, 50);
  endtask

  task automatic inverse;
    automatic int randomize_result;
    automatic int odd = 0;
    repeat (400) begin
      automatic Inverse iv = new;
      randomize_result = iv.randomize();
      `checkd(randomize_result, 1);
      `checkd(iv.x, 7'(iv.a * iv.b));
      if (iv.x[0]) ++odd;
    end
    `check_range(odd, 140, 260);
  endtask

  task automatic toggled;
    automatic int randomize_result;
    automatic Toggled tg = new;
    automatic int odd;
    for (int pass = 0; pass < 3; ++pass) begin
      // Off in the second pass, so x is free, odd for half the draws
      tg.c_def.constraint_mode(pass != 1);
      odd = 0;
      repeat (400) begin
        randomize_result = tg.randomize();
        `checkd(randomize_result, 1);
        if (pass != 1) `checkd(tg.x, 7'(tg.a * tg.b));
        if (tg.x[0]) ++odd;
      end
      if (pass == 1) begin
        `check_range(odd, 140, 260);
      end else begin
        `check_range(odd, 50, 150);
      end
    end
  endtask

  task automatic gated_sum;
    automatic int randomize_result;
    automatic GatedSum gs = new;
    repeat (4) begin
      randomize_result = gs.randomize();
      `checkd(randomize_result, 1);
      `checkd(gs.x, 7'(gs.a * (gs.q.sum() with (7'(item)))));
    end
  endtask

  // One call of each class of a cycle and of Prod, and three of one Toggled object, its
  // definition off in the second, whose solver log t_randomize_defined_product checks: the
  // variables of a cycle are spread, and Toggled's x when its definition is off
  task automatic spreads;
    automatic int randomize_result;
    automatic Cycle2 cy = new;
    automatic AliasCycle ac = new;
    automatic Prod p = new;
    automatic Toggled tg = new;
    for (int pass = 0; pass < 3; ++pass) begin
      tg.c_def.constraint_mode(pass == 1 ? 0 : 1);
      randomize_result = tg.randomize();
      `checkd(randomize_result, 1);
    end
    randomize_result = cy.randomize();
    `checkd(randomize_result, 1);
    randomize_result = ac.randomize();
    `checkd(randomize_result, 1);
    randomize_result = p.randomize();
    `checkd(randomize_result, 1);
  endtask

  task automatic self_peer;
    automatic int randomize_result;
    automatic int seen[int];
    repeat (100) begin
      automatic Leaf lf = new;
      lf.peer = lf;
      randomize_result = lf.randomize();
      `checkd(randomize_result, 1);
      seen[int'(lf.x)] = 1;
    end
    `check_range(seen.num(), 17, 128);
  endtask

  task automatic handle_cycle;
    automatic int randomize_result;
    automatic int seen[int];
    repeat (200) begin
      automatic HandleCycle hc = new;
      hc.peer = hc;
      randomize_result = hc.randomize();
      `checkd(randomize_result, 1);
      `checkd(hc.x, hc.y ^ hc.live);
      seen[int'(hc.y)] = 1;
    end
    `check_range(seen.num(), 33, 128);
  endtask

  task automatic ordered;
    automatic int randomize_result;
    automatic int odd = 0;
    repeat (400) begin
      automatic Ordered od = new;
      randomize_result = od.randomize();
      `checkd(randomize_result, 1);
      `checkd(od.x, 7'(od.a * od.b));
      if (od.x[0]) ++odd;
    end
    `check_range(odd, 60, 140);
  endtask

  initial begin
    if ($test$plusargs("SPREADS")) begin
      spreads();
    end else begin
      func_def();
      inverse();
      toggled();
      gated_sum();
      prod();
      free();
      chain();
      member();
      randc_draws();
      masked();
      soft_def();
      drawn();
      holder();
      cycle2();
      cycle3();
      alias_cycle();
      self_peer();
      handle_cycle();
      ordered();
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
