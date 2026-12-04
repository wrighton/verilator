// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A member of a member object of the objects of a rand handle array, read by a constraint
// before another constraint, or item, reads a member of the objects, is solved with them

class Sub;
  rand bit [7:0] y;
endclass

class Elem;
  rand bit [7:0] v;
  rand Sub s;
  function new();
    s = new;
  endfunction
endclass

// In one constraint
class Items;
  rand Elem a[2];
  constraint c {
    a[0].s.y == 8'd8;
    a[1].v < 8'd5;
  }
  function new();
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// In an earlier constraint
class Constraints;
  rand Elem a[2];
  constraint c_sub {a[0].s.y == 8'd8;}
  constraint c_elem {a[1].v < 8'd5;}
  function new();
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// In a class constraint, before an inline one
class Inline;
  rand Elem a[2];
  constraint c {a[1].s.y == 8'd6;}
  function new();
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Of a queue of handles
class Queue;
  rand Elem q[$];
  constraint c_sub {q[1].s.y == 8'd4;}
  constraint c_elem {foreach (q[i]) q[i].v < 8'd3;}
  function new();
    Elem e;
    repeat (2) begin
      e = new;
      q.push_back(e);
    end
  endfunction
endclass

module t;
  initial begin
    automatic Items it = new;
    automatic Constraints cs = new;
    automatic Inline il = new;
    automatic Queue qu = new;
    Elem old;
    Elem fresh;
    int randomize_result;

    randomize_result = it.randomize();
    `checkd(randomize_result, 1);
    `checkd(it.a[0].s.y, 8);
    `checkd(it.a[1].v < 5, 1);

    randomize_result = cs.randomize();
    `checkd(randomize_result, 1);
    `checkd(cs.a[0].s.y, 8);
    `checkd(cs.a[1].v < 5, 1);
    // A replaced object is neither read nor written
    old = cs.a[0];
    old.s.y = 8'd1;
    cs.a[0] = new;
    randomize_result = cs.randomize();
    `checkd(randomize_result, 1);
    `checkd(cs.a[0].s.y, 8);
    `checkd(old.s.y, 1);

    randomize_result = il.randomize() with {a[0].v == 8'd2;};
    `checkd(randomize_result, 1);
    `checkd(il.a[1].s.y, 6);
    `checkd(il.a[0].v, 2);

    randomize_result = qu.randomize();
    `checkd(randomize_result, 1);
    `checkd(qu.q[1].s.y, 4);
    foreach (qu.q[i]) `checkd(qu.q[i].v < 3, 1);
    // A removed object is not written, an added one is solved
    old = qu.q[1];
    old.v = 8'd9;
    void'(qu.q.pop_back());
    repeat (2) begin
      fresh = new;
      qu.q.push_back(fresh);
    end
    fresh.v = 8'd9;
    randomize_result = qu.randomize();
    `checkd(randomize_result, 1);
    `checkd(qu.q[1].s.y, 4);
    foreach (qu.q[i]) `checkd(qu.q[i].v < 3, 1);
    `checkd(old.v, 9);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
