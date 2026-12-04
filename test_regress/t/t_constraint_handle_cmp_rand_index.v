// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// Each successful randomize() of obj meets the comparison holds
`define never_violated(obj, holds) begin \
  automatic int bad = 0; \
  repeat (12) if (obj.randomize() != 0 && !(holds)) ++bad; \
  `checkd(bad, 0); \
end
// verilog_format: on

// Class handles, and arrays of them, whose value depends on a random variable through what
// selects them: randomize() never returns 1 with such a comparison not met. Handles a state
// index selects are compared as state.
class Item;
  int v;
endclass

class Node;
  rand Item p;
endclass

typedef struct {
  rand Item p;
  int w;
} rec_t;

typedef struct {
  int v;
  Item h;
} hs_t;

typedef struct {
  Item q[$];
  int v;
} qs_t;

typedef struct packed {
  bit [3:0] a;
  bit [3:0] b;
} ps_t;

typedef struct {rand bit [3:0] a;} gst_t;

class Fixed;
  Item a[4];
  Item h;
  rand bit [1:0] k;
  constraint c {a[k] == h;}
endclass

class QSlice;
  Item q[$];
  Item t[$];
  rand bit [1:0] k;
  // A slice at a random index is not solved for, with a warning
  // verilator lint_off CONSTRAINTIGN
  constraint c {q[k:k] == t;}
  // verilator lint_on CONSTRAINTIGN
endclass

class DSlice;
  Item d[];
  Item t[];
  rand bit [1:0] k;
  // A slice at a random index is not solved for, with a warning
  // verilator lint_off CONSTRAINTIGN
  constraint c {d[k:k] == t;}
  // verilator lint_on CONSTRAINTIGN
endclass

class RandQSlice;
  rand Item q[$];
  Item t[$];
  rand bit [1:0] k;
  // A slice at a random index is not solved for, with a warning
  // verilator lint_off CONSTRAINTIGN
  constraint c {q[k:k] == t;}
  // verilator lint_on CONSTRAINTIGN
endclass

class Func;
  Item a[4];
  Item h;
  rand bit [1:0] k;
  function Item f(bit [1:0] x);
    return a[x];
  endfunction
  constraint c {f(k) == h;}
endclass

// Also handles of random objects and structs a state index selects
class StateIndex;
  Item a[4];
  Item q[$];
  rand Node n[4];
  rand rec_t r[4];
  Item h;
  Item t[$];
  bit [1:0] k;
  rand bit [3:0] x;
  constraint c {
    a[k] == h;
    q[k:k] == t;
    n[k].p == h;
    r[k].p == h;
    x == 4'd9;
  }
endclass

// A struct holding a class handle or a queue an element a random index selects
class StructHandle;
  hs_t s[4];
  hs_t u;
  rand bit [1:0] k;
  constraint c {s[k] == u;}
endclass

class StructQueue;
  qs_t s[4];
  qs_t u;
  rand bit [1:0] k;
  constraint c {s[k] == u;}
endclass

// A packed struct is a value of the solver
class PackedStruct;
  rand ps_t p;
  ps_t s;
  constraint c {p == s;}
endclass

// A dynamic array of structs of rand_mode(0) a global constraint names, read by the constraints of its
// own class
class GInner;
  rand gst_t d[];
  rand bit [3:0] x;
  constraint c {foreach (d[i]) d[i].a < 4'd8 -> x < 4'd10;}
endclass

class GOuter;
  rand GInner in;
  constraint c {in.x == 4'd5;}
  function new;
    in = new;
  endfunction
endclass

module t;
  initial begin
    automatic GOuter go = new;
    automatic StructHandle sh = new;
    automatic StructQueue sq = new;
    automatic PackedStruct ps = new;
    automatic Fixed fx = new;
    automatic QSlice qs = new;
    automatic DSlice ds = new;
    automatic RandQSlice rq = new;
    automatic Func fn = new;
    automatic StateIndex si = new;
    int ok;

    fx.h = new;
    fx.a[2] = fx.h;
    fx.k = 2;  // At which the comparison holds, so it must constrain k
    `never_violated(fx, fx.a[fx.k] == fx.h)

    repeat (4) qs.q.push_back(null);
    qs.q[2] = new;
    qs.t.push_back(qs.q[2]);
    qs.k = 2;  // At which the comparison holds, so it must constrain k
    `never_violated(qs, qs.q[qs.k] == qs.t[0])

    ds.d = new[4];
    ds.d[2] = new;
    ds.t = new[1];
    ds.t[0] = ds.d[2];
    ds.k = 2;  // At which the comparison holds, so it must constrain k
    `never_violated(ds, ds.d[ds.k] == ds.t[0])

    repeat (4) begin
      automatic Item it = new;
      rq.q.push_back(it);
    end
    rq.t.push_back(rq.q[2]);
    rq.k = 2;  // At which the comparison holds, so it must constrain k
    `never_violated(rq, rq.q[rq.k] == rq.t[0])

    fn.h = new;
    fn.a[2] = fn.h;
    fn.k = 2;  // At which the comparison holds, so it must constrain k
    `never_violated(fn, fn.a[fn.k] == fn.h)

    si.h = new;
    si.a[2] = si.h;
    repeat (4) si.q.push_back(null);
    si.q[2] = si.h;
    si.t.push_back(si.h);
    foreach (si.n[i]) si.n[i] = new;
    si.n[2].p = si.h;
    si.r[2].p = si.h;
    si.k = 2;
    ok = si.randomize();
    `checkd(ok, 1);
    `checkd(si.x, 4'd9);
    `checkd(si.a[si.k] == si.h, 1);
    si.k = 1;
    ok = si.randomize();
    `checkd(ok, 0);

    foreach (sh.s[i]) sh.s[i].h = new;
    sh.u = sh.s[2];
    `never_violated(sh, sh.s[sh.k] == sh.u)
    foreach (sq.s[i]) sq.s[i].q.push_back(null);
    sq.s[2].q[0] = new;
    sq.u = sq.s[2];
    `never_violated(sq, sq.s[sq.k] == sq.u)
    ps.s = '{a: 4'd3, b: 4'd12};
    ok = ps.randomize();
    `checkd(ok, 1);
    `checkd(ps.p, ps.s);
    go.in.d = new[2];
    go.in.d.rand_mode(0);
    // Exercises its reference in the formats; result unsupported, not checked
    void'(go.randomize());
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
