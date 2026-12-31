// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// randomize() randomizes the variables that no constraint of the object's class names, also if a
// constraint of another class does, or one that the class replaces (IEEE 1800-2023 18.4, 18.5.2)

typedef struct {
  rand int a;
  rand int b;
} struct_t;

class Obj;
  rand int v;
endclass

class Base;
  rand int x;
  rand int y;
  rand int arr[3];
  rand int dyn[];
  rand int queue[$];
  rand int assoc[int];
  rand int sums[int];
  rand int uniq[$];
  rand struct_t s;
  rand Obj objs[2];
  function new;
    foreach (objs[i]) objs[i] = new;
  endfunction
  function void resize(int n);
    dyn = new[n];
    queue = {};
    assoc.delete();
    sums.delete();
    uniq = {};
    for (int i = 0; i < n; ++i) begin
      queue.push_back(0);
      assoc[i] = 0;
      sums[i] = 0;
      uniq.push_back(0);
    end
  endfunction
endclass

// Constrains the variable of another object only
class Packet extends Base;
  rand Base b;
  constraint c {b.x == 5;}
  function new;
    b = new;
  endfunction
endclass

class Cls1 extends Base;
  constraint c {
    foreach (arr[i]) arr[i] inside {[1 : 9]};
    foreach (dyn[i]) dyn[i] inside {[1 : 9]};
    foreach (queue[i]) queue[i] inside {[1 : 9]};
    foreach (assoc[i]) assoc[i] inside {[1 : 9]};
    sums.sum() == 5;
    unique {uniq};
    s.a inside {[1 : 9]};
    foreach (objs[i]) objs[i].v inside {[1 : 9]};
  }
endclass

// Has another constraint
class Cls2 extends Base;
  constraint c2 {y == 5;}
endclass

// Replaces the constraint
class Cls3 extends Cls1;
  constraint c {y == 5;}
endclass

// With a random index
class Base2;
  rand int assoc[int];
  rand bit [1:0] k;
  function new;
    assoc[0] = 0;
  endfunction
endclass

class Cls4 extends Base2;
  constraint c {
    k < 1;
    assoc[k] inside {[1 : 9]};
  }
endclass

class Cls5 extends Base2;
  rand int x;
  constraint c2 {x inside {[1 : 9]};}
endclass

module t;
  int res;

  // Each variable but y gets a new value in each call
  task automatic check(Base o);
    int sizes[3] = '{2, 5, 1};
    foreach (sizes[i]) begin
      o.resize(sizes[i]);
      repeat (3) begin
        automatic Base old = new o;
        automatic int v = o.objs[1].v;
        res = o.randomize();
        `checkd(res, 1);
        `checkd(o.x == old.x, 0);
        foreach (o.arr[j]) `checkd(o.arr[j] == old.arr[j], 0);
        foreach (o.dyn[j]) `checkd(o.dyn[j] == old.dyn[j], 0);
        foreach (o.queue[j]) `checkd(o.queue[j] == old.queue[j], 0);
        foreach (o.assoc[j]) `checkd(o.assoc[j] == old.assoc[j], 0);
        foreach (o.sums[j]) `checkd(o.sums[j] == old.sums[j], 0);
        foreach (o.uniq[j]) `checkd(o.uniq[j] == old.uniq[j], 0);
        `checkd(o.s.a == old.s.a, 0);
        `checkd(o.s.b == old.s.b, 0);
        `checkd(o.objs[1].v == v, 0);
      end
    end
  endtask

  initial begin
    automatic Packet p = new;
    automatic Cls1 c1 = new;
    automatic Cls2 c2 = new;
    automatic Cls3 c3 = new;
    c1.resize(2);
    res = c1.randomize();
    `checkd(res, 1);
    // A constraint of one call only
    res = c2.randomize() with {objs[1].v == 5;};
    `checkd(res, 1);
    check(p);
    `checkd(p.b.x, 5);
    check(c2);
    check(c3);
  end

  initial begin
    automatic Cls4 c4 = new;
    automatic Cls5 c5 = new;
    automatic int v;
    res = c4.randomize();
    `checkd(res, 1);
    repeat (3) begin
      v = c5.assoc[0];
      res = c5.randomize();
      `checkd(res, 1);
      `checkd(c5.assoc[0] == v, 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
