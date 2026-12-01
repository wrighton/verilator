// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Constraints of objects solved with their holder read, through non-rand class handles,
// objects the holder solves with them (IEEE 1800-2023 18.5.8)

class Cfg;
  rand bit [7:0] mode;
  constraint cm {mode inside {[1 : 200]};}
endclass

class Rd;
  Cfg cfg;
  rand bit [7:0] v;
  constraint cv {cfg != null -> v == cfg.mode + 8'd1;}
endclass

// Many readers of one object, all solved with it
class Flat;
  rand Cfg cfg;
  rand Rd r0, r1, r2, r3, r4, r5, r6, r7, r8, r9;
  rand Rd r10, r11, r12, r13, r14, r15, r16, r17, r18, r19;
  function new;
    cfg = new;
    r0 = new;
    r1 = new;
    r2 = new;
    r3 = new;
    r4 = new;
    r5 = new;
    r6 = new;
    r7 = new;
    r8 = new;
    r9 = new;
    r10 = new;
    r11 = new;
    r12 = new;
    r13 = new;
    r14 = new;
    r15 = new;
    r16 = new;
    r17 = new;
    r18 = new;
    r19 = new;
    r0.cfg = cfg;
    r1.cfg = cfg;
    r2.cfg = cfg;
    r3.cfg = cfg;
    r4.cfg = cfg;
    r5.cfg = cfg;
    r6.cfg = cfg;
    r7.cfg = cfg;
    r8.cfg = cfg;
    r9.cfg = cfg;
    r10.cfg = cfg;
    r11.cfg = cfg;
    r12.cfg = cfg;
    r13.cfg = cfg;
    r14.cfg = cfg;
    r15.cfg = cfg;
    r16.cfg = cfg;
    r17.cfg = cfg;
    r18.cfg = cfg;
    r19.cfg = cfg;
  endfunction
endclass

class Leaf;
  rand bit [7:0] x;
  constraint cx {x < 8'd250;}
endclass

// A reader solved with its container reads its own object, which the container solves
class Inner;
  rand Leaf leaf;
  Leaf rd;
  rand bit [7:0] v;
  constraint ci {rd != null -> v == rd.x;}
  function new;
    leaf = new;
    rd = leaf;
  endfunction
endclass

class Outer;
  rand Inner inner;
  rand Leaf leaf;
  function new;
    inner = new;
    leaf = new;
  endfunction
endclass

// Classes holding the same classes along many paths
class Node5;
  rand bit [7:0] z;
endclass

class Node4;
  rand Node5 a, b;
  function new;
    a = new;
    b = new;
  endfunction
endclass

class Node3;
  rand Node4 a, b;
  function new;
    a = new;
    b = new;
  endfunction
endclass

class Node2;
  rand Node3 a, b;
  function new;
    a = new;
    b = new;
  endfunction
endclass

class Node1;
  rand Node2 a, b;
  function new;
    a = new;
    b = new;
  endfunction
endclass

class Node0;
  rand Node1 a, b;
  function new;
    a = new;
    b = new;
  endfunction
endclass

// A reader holding a tree of distinct objects, declared before the object it reads
class ManyPaths;
  rand Node0 n;
  Leaf lp;
  rand bit [7:0] v;
  constraint cn {
    n.a.a.a.a.a.z < 8'd250;
    n.b.b.b.b.b.z < 8'd250;
  }
  constraint cr {lp != null -> v == lp.x;}
  function new;
    n = new;
  endfunction
endclass

class ManyHolder;
  rand ManyPaths r;
  rand Leaf leaf;
  function new;
    r = new;
    leaf = new;
    r.lp = leaf;
  endfunction
endclass

// Agents of an environment, each holding objects of its own, reading its configuration
class EnvCfg;
  rand bit [6:0] x;
  constraint cx {x inside {[10 : 100]};}
endclass

class EnvLeaf;
  rand bit [6:0] y;
endclass

class EnvSub;
  rand EnvLeaf l0, l1;
  constraint cl {l0.y < l1.y;}
  function new;
    l0 = new;
    l1 = new;
  endfunction
endclass

class Agent;
  EnvCfg cfg;
  rand EnvSub s0, s1;
  rand bit [6:0] v;
  constraint ca {
    v == cfg.x;
    s0.l0.y < s1.l1.y;
  }
  function new;
    s0 = new;
    s1 = new;
  endfunction
endclass

class Env;
  rand Agent b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11;
  rand Agent b12, b13, b14, b15, b16, b17, b18, b19, b20, b21, b22, b23;
  rand EnvCfg cfg;
  function new;
    cfg = new;
    b0 = new;
    b1 = new;
    b2 = new;
    b3 = new;
    b4 = new;
    b5 = new;
    b6 = new;
    b7 = new;
    b8 = new;
    b9 = new;
    b10 = new;
    b11 = new;
    b12 = new;
    b13 = new;
    b14 = new;
    b15 = new;
    b16 = new;
    b17 = new;
    b18 = new;
    b19 = new;
    b20 = new;
    b21 = new;
    b22 = new;
    b23 = new;
    b0.cfg = cfg;
    b1.cfg = cfg;
    b2.cfg = cfg;
    b3.cfg = cfg;
    b4.cfg = cfg;
    b5.cfg = cfg;
    b6.cfg = cfg;
    b7.cfg = cfg;
    b8.cfg = cfg;
    b9.cfg = cfg;
    b10.cfg = cfg;
    b11.cfg = cfg;
    b12.cfg = cfg;
    b13.cfg = cfg;
    b14.cfg = cfg;
    b15.cfg = cfg;
    b16.cfg = cfg;
    b17.cfg = cfg;
    b18.cfg = cfg;
    b19.cfg = cfg;
    b20.cfg = cfg;
    b21.cfg = cfg;
    b22.cfg = cfg;
    b23.cfg = cfg;
  endfunction
endclass

// A tree of repeated classes, read by an object declared before it
class Tiny;
  rand bit [3:0] t;
  constraint ct {t < 4'd14;}
endclass

class TreeSub;
  rand Tiny k1, k2, k3, k4;
  rand bit [3:0] q;
  constraint cq {
    q == (k1.t ^ k2.t);
    k3.t != k4.t;
  }
  function new;
    k1 = new;
    k2 = new;
    k3 = new;
    k4 = new;
  endfunction
endclass

class TreeLeaf;
  rand TreeSub s1, s2, s3, s4;
  rand bit [3:0] y;
  constraint cy {
    y == s1.q + s2.q;
    s3.q != s4.q;
  }
  function new;
    s1 = new;
    s2 = new;
    s3 = new;
    s4 = new;
  endfunction
endclass

class TreeNode;
  rand TreeLeaf a, b, c, d;
  rand bit [3:0] x;
  constraint cx {
    x < 4'd12;
    a.y != b.y;
    c.y != d.y;
  }
  function new;
    a = new;
    b = new;
    c = new;
    d = new;
  endfunction
endclass

class TreeReader;
  TreeNode ln;
  rand bit [3:0] v;
  constraint cr {ln != null -> v == ln.x;}
endclass

class TreeTop;
  rand TreeReader r;
  rand TreeNode n0;
  function new;
    r = new;
    n0 = new;
    r.ln = n0;
  endfunction
endclass

module t;
  initial begin
    Flat f;
    Outer o;
    ManyHolder m;
    Env e;
    TreeTop tt;
    int result;
    f = new;
    o = new;
    m = new;
    e = new;
    tt = new;
    for (int i = 0; i < 20; ++i) begin
      result = f.randomize();
      `checkd(result, 1);
      `checkd(f.r0.v, f.cfg.mode + 8'd1);
      `checkd(f.r9.v, f.cfg.mode + 8'd1);
      `checkd(f.r19.v, f.cfg.mode + 8'd1);
      result = o.randomize();
      `checkd(result, 1);
      `checkd(o.inner.v, o.inner.leaf.x);
      result = m.randomize();
      `checkd(result, 1);
      `checkd(m.r.v, m.leaf.x);
      result = e.randomize();
      `checkd(result, 1);
      `checkd(e.b5.v, e.cfg.x);
      `checkd(e.b17.v, e.cfg.x);
      `checkd(e.b0.v, e.cfg.x);
      `checkd(e.b11.v, e.cfg.x);
      `checkd(e.b23.v, e.cfg.x);
      result = tt.randomize();
      `checkd(result, 1);
      `checkd(tt.r.v, tt.n0.x);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
