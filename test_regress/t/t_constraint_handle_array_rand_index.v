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

// Arrays of class handles whose value depends on a random variable through what selects them,
// as a slice at a random index or a member of an element a random index selects:
// randomize() never returns 1 with such a comparison not met. Arrays a state index selects
// are compared as state.
class Item;
  int v;
endclass

typedef struct {
  Item arr[2];
  rand bit [3:0] w;
} st_t;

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

class StructMember;
  st_t s[4];
  Item t[2];
  rand bit [1:0] k;
  constraint c {s[k].arr == t;}
endclass

class RandStructMember;
  rand st_t s[4];
  Item t[2];
  rand bit [1:0] k;
  constraint c {s[k].arr == t;}
endclass

class StateIndex;
  Item q[$];
  Item t[$];
  st_t s[4];
  Item u[2];
  bit [1:0] k;
  rand bit [3:0] x;
  constraint c {
    q[k:k] == t;
    s[k].arr == u;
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
    automatic QSlice qs = new;
    automatic DSlice ds = new;
    automatic RandQSlice rq = new;
    automatic StructMember sm = new;
    automatic RandStructMember rs = new;
    automatic StateIndex si = new;
    int ok;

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

    foreach (sm.t[i]) sm.t[i] = new;
    sm.s[2].arr = sm.t;
    sm.k = 2;  // At which the comparison holds, so it must constrain k
    `never_violated(sm, sm.s[sm.k].arr == sm.t)

    foreach (rs.t[i]) rs.t[i] = new;
    rs.s[2].arr = rs.t;
    rs.k = 2;  // At which the comparison holds, so it must constrain k
    `never_violated(rs, rs.s[rs.k].arr == rs.t)

    repeat (4) si.q.push_back(null);
    si.q[2] = new;
    si.t.push_back(si.q[2]);
    foreach (si.u[i]) si.u[i] = new;
    si.s[2].arr = si.u;
    si.k = 2;
    ok = si.randomize();
    `checkd(ok, 1);
    `checkd(si.x, 4'd9);
    `checkd(si.s[si.k].arr == si.u, 1);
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
