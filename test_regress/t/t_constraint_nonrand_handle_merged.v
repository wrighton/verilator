// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Objects of classes reached along many paths, merged by their own class at runtime, read
// through non-rand class handles the objects the solve randomizes (IEEE 1800-2023 18.5.8)

// A class graph of many paths to the same classes: each holds the next three
class DagLeaf;
  rand bit [7:0] x;
  constraint cl {x < 8'd200;}
endclass

class Dag9;
  rand DagLeaf leaf;
  DagLeaf rd;
  rand bit [7:0] v;
  rand bit [7:0] w[2];
  constraint k {rd != null -> v == rd.x;}
  // A read through a handle that may be null, under a predicate of a range: its guards are
  // declared once
  constraint g {
    foreach (w[i]) {
      if (rd.x inside {[64 : 127]}) w[i] < 15;
      else if (rd.x inside {[128 : 199]}) w[i] < 12;
    }
  }
  function new;
    leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    foreach (w[i]) begin
      if (leaf.x inside {[64 : 127]} && w[i] >= 15) n++;
      if (leaf.x inside {[128 : 199]} && w[i] >= 12) n++;
    end
    return n;
  endfunction
endclass

class Dag8;
  rand Dag9 h1;
  rand DagLeaf leaf;
  DagLeaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new; leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    return n;
  endfunction
endclass

class Dag7;
  rand Dag8 h1;
  rand Dag9 h2;
  rand DagLeaf leaf;
  DagLeaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new; h2 = new; leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    return n;
  endfunction
endclass

class Dag6;
  rand Dag7 h1;
  rand Dag8 h2;
  rand Dag9 h3;
  rand DagLeaf leaf;
  DagLeaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new; h2 = new; h3 = new; leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    n += h3.check();
    return n;
  endfunction
endclass

class Dag5;
  rand Dag6 h1;
  rand Dag7 h2;
  rand Dag8 h3;
  rand DagLeaf leaf;
  DagLeaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new; h2 = new; h3 = new; leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    n += h3.check();
    return n;
  endfunction
endclass

class Dag4;
  rand Dag5 h1;
  rand Dag6 h2;
  rand Dag7 h3;
  rand DagLeaf leaf;
  DagLeaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new; h2 = new; h3 = new; leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    n += h3.check();
    return n;
  endfunction
endclass

class Dag3;
  rand Dag4 h1;
  rand Dag5 h2;
  rand Dag6 h3;
  rand DagLeaf leaf;
  DagLeaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new; h2 = new; h3 = new; leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    n += h3.check();
    return n;
  endfunction
endclass

class Dag2;
  rand Dag3 h1;
  rand Dag4 h2;
  rand Dag5 h3;
  rand DagLeaf leaf;
  DagLeaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new; h2 = new; h3 = new; leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    n += h3.check();
    return n;
  endfunction
endclass

class Dag1;
  rand Dag2 h1;
  rand Dag3 h2;
  rand Dag4 h3;
  rand DagLeaf leaf;
  DagLeaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new; h2 = new; h3 = new; leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    n += h3.check();
    return n;
  endfunction
endclass

class Dag0;
  rand Dag1 h1;
  rand Dag2 h2;
  rand Dag3 h3;
  rand DagLeaf leaf;
  DagLeaf rd;
  rand bit [7:0] v;
  constraint k {rd != null -> v == rd.x;}
  function new;
    h1 = new; h2 = new; h3 = new; leaf = new;
    rd = leaf;
  endfunction
  function int check;
    int n = 0;
    if (v != leaf.x) n++;
    n += h1.check();
    n += h2.check();
    n += h3.check();
    return n;
  endfunction
endclass

// A tree of objects of the same classes, each reading an object it holds, under objects
// reading an object held by the root
class TreeCfg;
  rand bit [6:0] x;
  constraint c {x inside {[10 : 100]};}
endclass

class Tree4;
  rand bit [6:0] v;
  rand bit [3:0] p, q;
  constraint cp {p < q;}
  function new;
  endfunction
  function int check;
    int n = 0;
    if (!(p < q)) n++;
    return n;
  endfunction
endclass

class Tree3;
  rand bit [6:0] v;
  rand bit [3:0] p, q;
  rand Tree4 h0;
  rand Tree4 h1;
  Tree4 rd;
  constraint cp {p < q;}
  constraint cv {rd != null -> v != rd.v;}
  function new;
    h0 = new;
    h1 = new;
    rd = h0;
  endfunction
  function int check;
    int n = 0;
    if (!(p < q) || v == h0.v) n++;
    n += h0.check();
    n += h1.check();
    return n;
  endfunction
endclass

class Tree2;
  rand bit [6:0] v;
  rand bit [3:0] p, q;
  rand Tree3 h0;
  rand Tree3 h1;
  Tree3 rd;
  constraint cp {p < q;}
  constraint cv {rd != null -> v != rd.v;}
  function new;
    h0 = new;
    h1 = new;
    rd = h0;
  endfunction
  function int check;
    int n = 0;
    if (!(p < q) || v == h0.v) n++;
    n += h0.check();
    n += h1.check();
    return n;
  endfunction
endclass

class Tree1;
  TreeCfg cfg;
  rand bit [6:0] v;
  rand bit [3:0] p, q;
  rand Tree2 h0;
  rand Tree2 h1;
  constraint cp {p < q;}
  constraint cv {cfg != null -> v == cfg.x;}
  function new;
    h0 = new;
    h1 = new;
  endfunction
  function int check;
    int n = 0;
    if (!(p < q) || v != cfg.x) n++;
    n += h0.check();
    n += h1.check();
    return n;
  endfunction
endclass

class TreeEnv;
  rand TreeCfg cfg;
  rand Tree1 a0;
  rand Tree1 a1;
  rand Tree1 a2;
  rand Tree1 a3;
  rand Tree1 a4;
  rand Tree1 a5;
  rand Tree1 a6;
  rand Tree1 a7;
  rand Tree1 a8;
  rand Tree1 a9;
  rand Tree1 a10;
  rand Tree1 a11;
  rand Tree1 a12;
  rand Tree1 a13;
  rand Tree1 a14;
  rand Tree1 a15;
  function new;
    cfg = new;
    a0 = new;
    a0.cfg = cfg;
    a1 = new;
    a1.cfg = cfg;
    a2 = new;
    a2.cfg = cfg;
    a3 = new;
    a3.cfg = cfg;
    a4 = new;
    a4.cfg = cfg;
    a5 = new;
    a5.cfg = cfg;
    a6 = new;
    a6.cfg = cfg;
    a7 = new;
    a7.cfg = cfg;
    a8 = new;
    a8.cfg = cfg;
    a9 = new;
    a9.cfg = cfg;
    a10 = new;
    a10.cfg = cfg;
    a11 = new;
    a11.cfg = cfg;
    a12 = new;
    a12.cfg = cfg;
    a13 = new;
    a13.cfg = cfg;
    a14 = new;
    a14.cfg = cfg;
    a15 = new;
    a15.cfg = cfg;
  endfunction
  function int check;
    int n = 0;
    n += a0.check();
    n += a1.check();
    n += a2.check();
    n += a3.check();
    n += a4.check();
    n += a5.check();
    n += a6.check();
    n += a7.check();
    n += a8.check();
    n += a9.check();
    n += a10.check();
    n += a11.check();
    n += a12.check();
    n += a13.check();
    n += a14.check();
    n += a15.check();
    return n;
  endfunction
endclass

// Merged as a derived class declares constraints: a reading object reads an object held
// deeper by the container
class MrgBase;
  rand bit [3:0] q;
  constraint cq {q < 4'd9;}
endclass

class MrgLeaf;
  rand bit [3:0] x;
  constraint cx {x inside {[3 : 13]};}
endclass

class MrgBox;
  rand MrgLeaf c;
  function new;
    c = new;
  endfunction
endclass

class MrgReader;
  MrgLeaf lc;
  bit clash;
  rand bit [3:0] w;
  constraint cw {lc != null -> w == lc.x;}
  constraint cc {clash -> w != lc.x;}
endclass

class MrgTop extends MrgBase;
  rand MrgReader r;
  rand MrgBox b;
  function new;
    r = new;
    b = new;
  endfunction
endclass

// Merged as a derived class declares constraints: a read whose value changes between calls
class MrgOther;
  rand bit [6:0] v;
endclass

class MrgIn;
  MrgOther o;
  rand bit [6:0] y, z;
  constraint c {
    o != null -> y == o.v;
    z > 7'd50;
  }
endclass

class MrgInDerived extends MrgIn;
  constraint cd {y < 7'd127;}
endclass

class MrgOuter;
  rand MrgIn in;
  rand bit [6:0] m;
  constraint cm {m < in.z;}
  function new;
    in = new;
  endfunction
endclass

// A variable named as an indexed SMT literal's symbol, as (_ bv0 7), of a class that would be
// merged
class MrgDiv;
  rand bit [6:0] bv0, d, e;
  constraint c {
    d == bv0;
    bv0 > 7'd9;
    e == bv0 / d;
  }
endclass

class MrgDivDerived extends MrgDiv;
  constraint cd {e < 7'd127;}
endclass

class MrgDivHolder;
  rand MrgDiv div;
  function new;
    div = new;
  endfunction
endclass

class MrgDivHolderDerived extends MrgDivHolder;
  constraint ch {div.d > 7'd0;}
endclass

// Arrays of objects merged as a derived class declares constraints, reading an object held
// by their holder
class MrgArrCfg;
  rand bit [6:0] x;
  constraint c {x inside {[10 : 100]};}
endclass

class MrgArrReader;
  MrgArrCfg cfg;
  rand bit [6:0] v;
  constraint cv {cfg != null -> v == cfg.x;}
endclass

class MrgArrReaderDerived extends MrgArrReader;
  constraint cd {v < 7'd127;}
endclass

class MrgArrEnv;
  rand MrgArrCfg cfg;
  rand MrgArrReader fixed[3];
  rand MrgArrReader queue[$];
  function new;
    cfg = new;
    foreach (fixed[i]) begin
      fixed[i] = new;
      fixed[i].cfg = cfg;
    end
    repeat (2) begin
      automatic MrgArrReader r = new;
      r.cfg = cfg;
      queue.push_back(r);
    end
  endfunction
endclass

// randc variables of an object merged three levels down, also read by the root through a
// non-rand handle, keep their cycle (IEEE 1800-2023 18.4.2) with the root randomized alone
class MrgRcLeaf;
  randc bit [2:0] rc;
  rand bit [7:0] x;
  constraint cl {
    rc != 3'd7;
    x < 8'd200;
  }
endclass

class MrgRcLeafDerived extends MrgRcLeaf;
  constraint cd {x != 8'd5;}
endclass

class MrgRcC;
  rand MrgRcLeaf leaf;
  rand bit [7:0] w;
  constraint cc {w != leaf.x;}
  function new;
    leaf = new;
  endfunction
endclass

class MrgRcCDerived extends MrgRcC;
  constraint cd {w != 8'd8;}
endclass

class MrgRcB;
  rand MrgRcC c;
  rand bit [7:0] u;
  constraint cb {u != c.w;}
  function new;
    c = new;
  endfunction
endclass

class MrgRcBDerived extends MrgRcB;
  constraint cd {u != 8'd9;}
endclass

class MrgRcA;
  rand MrgRcB b;
  MrgRcLeaf deep;
  rand bit [7:0] z;
  constraint dz {deep != null -> z == deep.x;}
  function new;
    b = new;
    deep = b.c.leaf;
  endfunction
endclass

class MrgRcADerived extends MrgRcA;
  constraint cd {z != 8'd3;}
endclass

class MrgRcTop;
  rand MrgRcA a;
  rand bit [7:0] q;
  constraint ct {q != a.z;}
  function new;
    a = new;
  endfunction
endclass

module t;
  initial begin
    automatic MrgRcTop rcTop = new;
    automatic bit [7:0] rcSeen;
    automatic MrgArrEnv arrs = new;
    automatic MrgOther other = new;
    automatic MrgOuter outer = new;
    automatic MrgDivHolderDerived divs = new;
    automatic Dag0 dag = new;
    automatic Dag4 dag4 = new;
    automatic TreeEnv tree = new;
    automatic MrgTop top = new;
    automatic MrgTop lone = new;
    automatic int result;
    automatic bit [3:0] w, x, q;
    top.r.lc = top.b.c;
    repeat (4) begin
      result = dag.randomize();
      `checkd(result, 1);
      `checkd(dag.check(), 0);
      // Randomized itself, as merged
      result = dag4.randomize();
      `checkd(result, 1);
      `checkd(dag4.check(), 0);
      result = tree.randomize();
      `checkd(result, 1);
      `checkd(tree.check(), 0);
      result = top.randomize();
      `checkd(result, 1);
      `checkd(top.r.w, top.b.c.x);
      // Read through a null handle, then through one to the object read
      result = lone.randomize();
      `checkd(result, 1);
    end
    lone.r.lc = lone.b.c;
    repeat (4) begin
      result = lone.randomize();
      `checkd(result, 1);
      `checkd(lone.r.w, lone.b.c.x);
    end
    // rand_mode off: the value read, kept
    top.b.c.x.rand_mode(0);
    top.b.c.x = 4'd7;
    repeat (4) begin
      result = top.randomize();
      `checkd(result, 1);
      `checkd(top.b.c.x, 4'd7);
      `checkd(top.r.w, 4'd7);
    end
    top.b.c.x.rand_mode(1);
    outer.in.o = other;
    for (int i = 0; i < 8; ++i) begin
      other.v = 7'(i + 3);
      result = outer.randomize();
      `checkd(result, 1);
      `checkd(outer.in.y, other.v);
      result = outer.in.randomize();
      `checkd(result, 1);
      `checkd(outer.in.y, other.v);
    end
    repeat (2) begin
      rcSeen = '0;
      repeat (7) begin
        result = rcTop.randomize();
        `checkd(result, 1);
        `checkd(rcTop.a.z, rcTop.a.b.c.leaf.x);
        `checkd(rcSeen[rcTop.a.b.c.leaf.rc], 1'b0);
        rcSeen[rcTop.a.b.c.leaf.rc] = 1'b1;
      end
    end
    repeat (3) begin
      rcSeen = '0;
      repeat (7) begin
        result = rcTop.a.randomize();
        `checkd(result, 1);
        `checkd(rcTop.a.z, rcTop.a.b.c.leaf.x);
        `checkd(rcSeen[rcTop.a.b.c.leaf.rc], 1'b0);
        rcSeen[rcTop.a.b.c.leaf.rc] = 1'b1;
      end
    end
    repeat (4) begin
      result = arrs.randomize();
      `checkd(result, 1);
      foreach (arrs.fixed[i]) `checkd(arrs.fixed[i].v, arrs.cfg.x);
      foreach (arrs.queue[i]) `checkd(arrs.queue[i].v, arrs.cfg.x);
    end
    repeat (4) begin
      result = divs.randomize();
      `checkd(result, 1);
      `checkd(divs.div.e, 7'd1);
    end
    // A call that fails changes no object, also those merged through another
    w = top.r.w;
    x = top.b.c.x;
    q = top.q;
    top.r.clash = 1;
    result = top.randomize();
    `checkd(result, 0);
    `checkd(top.r.w, w);
    `checkd(top.b.c.x, x);
    `checkd(top.q, q);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
