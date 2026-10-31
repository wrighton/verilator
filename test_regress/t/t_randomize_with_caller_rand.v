// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Variables of the caller's scope in an inline constraint are state values,
// even when the caller declares them rand (IEEE 1800-2023 18.7)

typedef int int_arr_t[];

typedef struct {int unsigned a;} pair_t;

class Item;
  rand int unsigned x;
  rand int unsigned y;
  static int unsigned bound;
  // Same class as the object: local::x is this object's x, not the peer's
  function int randomize_peer(Item peer);
    return peer.randomize() with {
      x inside {[4:5]};
      x != local::x;
    };
  endfunction
endclass

class Other;
  static rand int unsigned s;
endclass

function automatic Item mk(int unsigned x);
  mk = new;
  mk.x = x;
endfunction

class Holder;
  rand Item q[$];
endclass

class Elem;
  rand bit [1:0] a;
  rand bit [2:0] b;
endclass

// Each of the 3 * 5 values once: the first object is randomized with the holder, the others
// one by one after it, each different from those before
class Outer;
  rand Elem done[$];
  constraint c_cur {
    done[0].a == 1;
    done[0].b < 5;
  }
  function new();
    Elem cur = new;
    done.push_back(cur);
  endfunction
  function void post_randomize();
    int randomize_result;
    while (done.size() < 15) begin
      Elem next = new;
      randomize_result = next.randomize() with {
        next.b < 5;
        next.a != 3;
        foreach (done[i]) {next.a, next.b} != {done[i].a, done[i].b};
      };
      `checkd(randomize_result, 1);
      done.push_back(next);
    end
  endfunction
endclass

class Caller;
  rand Item q[$];
  rand Item dyn[];
  rand Item fixd[3];
  rand Item assoc[int];
  rand Item h;
  rand pair_t sq[$];
  rand pair_t s;
  rand int unsigned lim;
  rand Holder hold;
  rand int_arr_t md[];
  rand int unsigned idx;

  function void fill();
    dyn = new[3];
    md = new[2];
    md[1] = new[2];
    hold = new;
    for (int i = 0; i < 3; i++) begin
      q.push_back(mk(i + 1));
      dyn[i] = mk(i + 1);
      fixd[i] = mk(i + 1);
      assoc[i * 5] = mk(i + 1);
      sq.push_back('{a: i + 1});
      hold.q.push_back(mk(i + 1));
    end
    h = mk(1);
    s.a = 2;
    lim = 3;
    md[1][1] = 4;
    Item::bound = 4;
    Other::s = 4;
    idx = 2;
  endfunction

  // The randomized x can only be 4 when the caller's values are honored
  function void check(Item c, int randomize_result);
    `checkd(randomize_result, 1);
    `checkd(c.x, 4);
    c.x = 0;
    foreach (q[j]) `checkd(q[j].x, j + 1);
    `checkd(h.x, 1);
    `checkd(s.a, 2);
    `checkd(lim, 3);
  endfunction

  function void run();
    automatic Item c = new;
    automatic int randomize_result;
    automatic int unsigned v;
    repeat (20) begin
      randomize_result = c.randomize() with {
        c.x inside {[1:4]};
        foreach (q[j]) c.x != q[j].x;
      };
      check(c, randomize_result);
      randomize_result = c.randomize() with {
        x inside {[1:4]};
        foreach (q[j]) x != q[j].x;
      };
      check(c, randomize_result);
      randomize_result = c.randomize() with {
        x inside {[1:4]};
        foreach (local::q[j]) x != local::q[j].x;
      };
      check(c, randomize_result);
      randomize_result = c.randomize() with {
        x inside {[1:4]};
        x != q[0].x;
        x != q[1].x;
        x != q[2].x;
      };
      check(c, randomize_result);
      randomize_result = c.randomize() with {
        x inside {[1:4]};
        foreach (dyn[j]) x != dyn[j].x;
      };
      check(c, randomize_result);
      randomize_result = c.randomize() with {
        x inside {[1:4]};
        foreach (fixd[j]) x != fixd[j].x;
      };
      check(c, randomize_result);
      randomize_result = c.randomize() with {
        x inside {[1:4]};
        foreach (assoc[j]) x != assoc[j].x;
      };
      check(c, randomize_result);
      randomize_result = c.randomize() with {
        x inside {[1:4]};
        foreach (sq[j]) x != sq[j].a;
      };
      check(c, randomize_result);
      randomize_result = c.randomize() with {
        x inside {[1:4]};
        foreach (hold.q[j]) x != hold.q[j].x;
      };
      check(c, randomize_result);
      randomize_result = c.randomize() with {
        x inside {[1:4]};
        x != h.x;
        x != s.a;
        x != lim;
      };
      check(c, randomize_result);
      randomize_result = c.randomize() with {x == md[1][1];};
      check(c, randomize_result);
      randomize_result = c.randomize() with {
        x inside {[3:bound]};
        x != lim;
      };
      check(c, randomize_result);
      randomize_result = c.randomize() with {x == q[idx].x + 1;};
      check(c, randomize_result);
      `checkd(idx, 2);
      randomize_result = c.randomize() with {x == Other::s;};
      check(c, randomize_result);
      `checkd(Other::s, 4);
      c.x = 5;
      randomize_result = c.randomize_peer(h);
      `checkd(randomize_result, 1);
      `checkd(h.x, 4);
      `checkd(c.x, 5);
      h.x = 1;
      randomize_result = std::randomize(v) with {
        v inside {[1:4]};
        foreach (q[j]) v != q[j].x;
      };
      `checkd(randomize_result, 1);
      `checkd(v, 4);
    end
  endfunction
endclass

// A static rand member of a class the object reaches through a rand class handle is a
// random variable of the object, not a caller variable
class Shared;
  static rand int unsigned s;
  constraint c {s inside {[0 : 50]};}
endclass

class SharedHolder;
  rand Shared sh;
  rand int unsigned y;
  function new();
    sh = new;
  endfunction
endclass

module t;
  initial begin
    automatic SharedHolder sh = new;
    automatic int randomize_result;
    randomize_result = sh.randomize() with {
      Shared::s == 9;
      y == Shared::s;
    };
    `checkd(randomize_result, 1);
    `checkd(Shared::s, 9);
    `checkd(sh.y, 9);
    randomize_result = sh.randomize() with {
      sh.s == 11;
      y == sh.s;
    };
    `checkd(randomize_result, 1);
    `checkd(Shared::s, 11);
    `checkd(sh.y, 11);
  end

  initial begin
    automatic Caller c = new;
    automatic int randomize_result;
    automatic Outer holder;
    automatic int seen[int];
    c.fill();
    c.run();
    repeat (3) begin
      holder = new;
      seen.delete();
      randomize_result = holder.randomize();
      `checkd(randomize_result, 1);
      `checkd(holder.done.size(), 15);
      `checkd(holder.done[0].a, 1);
      foreach (holder.done[i]) begin
        `checkd(holder.done[i].a < 3 && holder.done[i].b < 5, 1);
        seen[{27'd0, holder.done[i].a, holder.done[i].b}] = i;
      end
      `checkd(seen.size(), 15);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
