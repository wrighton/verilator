// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// randomize() calls by user code during a randomize() call: each randomizes its object and calls
// its callbacks, and the call it is in randomizes the object again as one of its members
// (IEEE 1800-2023 18.6.1, 18.6.2); a call reaching an object whose randomization is in progress
// joins it

class Leaf;
  rand bit [7:0] v;
  int pre;
  int post;
  bit bad;
  constraint c {bad -> v != v;}
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

// A rand member randomized by the holder's pre_randomize() and post_randomize()
class UserHolder;
  rand Leaf a;
  rand bit [7:0] x;
  bit in_pre;
  bit in_post;
  int nested_ok;
  function new;
    a = new;
  endfunction
  function void pre_randomize();
    if (in_pre) nested_ok = a.randomize();
  endfunction
  function void post_randomize();
    if (in_post) nested_ok = a.randomize();
  endfunction
endclass

// The same with the member on a cycle of rand handles
typedef class CycB;

class CycA;
  rand CycB b;
  rand bit [7:0] v;
  int pre;
  int post;
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class CycB;
  rand CycA a;
endclass

class CycHolder;
  rand CycA a;
  rand bit [7:0] x;
  function new;
    a = new;
    a.b = new;
    a.b.a = a;
  endfunction
  function void pre_randomize();
    if (a.randomize() != 1) $stop;
  endfunction
endclass

// A configuration whose pre_randomize() randomizes each of its sub-configurations
class SubCfg;
  rand bit [7:0] v;
  int pre;
  int post;
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class WideCfg;
  rand SubCfg subs[8];
  rand bit [7:0] x;
  function new;
    foreach (subs[i]) subs[i] = new;
  endfunction
  function void pre_randomize();
    foreach (subs[i]) if (subs[i].randomize() != 1) $stop;
  endfunction
endclass

// An object whose callbacks call randomize() of itself: each is a call of its own, as any call by
// user code (the callbacks stop the recursion)
class SelfCaller;
  rand bit [7:0] v;
  int pre;
  int post;
  int nested_ok;
  bit from_pre;
  function void pre_randomize();
    ++pre;
    if (from_pre && pre < 3) nested_ok = this.randomize();
  endfunction
  function void post_randomize();
    ++post;
    if (!from_pre && post < 6) nested_ok = this.randomize();
  endfunction
endclass

// An object whose pre_randomize() calls randomize() of an object holding it: that call's walk
// reaches the object, whose randomization is in progress, and joins it
typedef class JoinB;

class JoinA;
  rand JoinB b;
  rand bit [7:0] v;
  int pre;
  int post;
  constraint c_v {v < 8'd50;}
  function void pre_randomize();
    ++pre;
    if (b.randomize() != 1) $stop;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class JoinB;
  rand JoinA a;
  rand bit [7:0] v;
  int pre;
  int post;
  constraint c_v {v > 8'd100; v > a.v;}
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

// An object reached by its holder through two handles, randomized by user code of a callback
// of another member between the holder's two visits: once for that call and once for the
// holder's, whichever phase the call is made in
class AliasLeaf;
  rand bit [6:0] v;
  int pre;
  int post;
  constraint c_v {v < 7'd60;}
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class AliasTrigger;
  AliasLeaf leaf;
  bit in_post;
  int calls;
  function void pre_randomize();
    if (!in_post) calls += leaf.randomize();
  endfunction
  function void post_randomize();
    if (in_post) calls += leaf.randomize();
  endfunction
endclass

class AliasHolder;
  rand AliasLeaf first;
  rand AliasTrigger trigger;
  rand AliasLeaf last;
endclass

// An object whose pre_randomize() calls its own randomize(), then randomize() of an object
// holding it: that call's walk reaches the object, whose randomization by the first call is
// still in progress, and joins it (the second limit only bounds a broken join)
typedef class MarkH;

class MarkA;
  rand bit [7:0] x;
  int pre;
  int post;
  int depth;
  MarkH h;
  function void pre_randomize();
    ++pre;
    if (depth == 0 && pre < 50) begin
      ++depth;
      if (this.randomize() != 1) $stop;
      --depth;
    end
    if (h != null && depth == 0 && pre < 50) begin
      if (h.randomize() != 1) $stop;
    end
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class MarkH;
  rand MarkA a;
  int pre;
  function void pre_randomize();
    ++pre;
  endfunction
endclass

// An object whose pre_randomize() calls its own randomize() twice and randomize() of its holder,
// to a depth of two: each own call runs as a call of user code, the holder's walk joins it
typedef class DeepA;

class DeepH;
  rand DeepA a;
  rand bit [3:0] k;
endclass

class DeepA;
  rand bit [3:0] v;
  DeepH h;
  int pres;
  int depth;
  function void pre_randomize();
    ++pres;
    if (depth < 2) begin
      ++depth;
      void'(this.randomize());
      void'(this.randomize());
      if (h != null) void'(h.randomize());
      --depth;
    end
  endfunction
endclass

// A nested call that fails leaves its object marked as in progress, and stamped; later calls of
// the same outer call, one walking the object as a member and then the outer call itself, still
// randomize it: the mark and stamps are of a call no longer in progress
class SibLeaf;
  rand bit [7:0] v;
  bit bad;
  int pre;
  int post;
  constraint c {
    bad -> v != v;
    v < 8'd100;
  }
  function void pre_randomize();
    ++pre;
  endfunction
  function void post_randomize();
    ++post;
  endfunction
endclass

class SibHolder;
  rand SibLeaf l;
endclass

class SibFail;
  SibLeaf l;
  int ok = -1;
  function void pre_randomize();
    l.bad = 1;
    ok = l.randomize();
    l.bad = 0;
  endfunction
endclass

class SibWalk;
  SibHolder h;
  int ok = -1;
  function void pre_randomize();
    ok = h.randomize();
  endfunction
endclass

class SibTop;
  rand SibFail f;
  rand SibWalk w;
  rand SibLeaf direct;
  rand bit [3:0] k;
endclass

// An object whose own rand handle makes its randomize() begin a call, and whose rand struct holds
// two objects, each randomized in a frame of its own, both holding a leaf: randomized by user code
// of a later member's post_randomize() after the outer call randomized the leaf, the leaf's
// callbacks run once in that call, whichever of the two frames reaches it
class FrameSh;
  rand AliasLeaf l;
  rand bit [3:0] k;
endclass

typedef struct {
  rand FrameSh s1;
  rand FrameSh s2;
} frame_pair_t;

class FrameY;
  rand AliasLeaf own;
  rand frame_pair_t s;
endclass

class FrameTrig;
  FrameY y;
  int ok = -1;
  function void post_randomize();
    ok = y.randomize();
  endfunction
endclass

class FrameOuter;
  rand AliasLeaf l;
  rand FrameTrig t;
endclass

// An object whose rand handles are all in a rand struct, holding a leaf through two of them:
// randomized by user code of a later member's post_randomize() after the outer call randomized
// the leaf, that call randomizes the leaf too, once; and once in a call of its own
class StructSh;
  rand AliasLeaf l;
  rand bit [3:0] k;
endclass

typedef struct {
  rand StructSh s1;
  rand StructSh s2;
} struct_pair_t;

class StructOnly;
  rand struct_pair_t s;
  rand bit [3:0] y;
endclass

class StructTrig;
  StructOnly x;
  int ok = -1;
  function void post_randomize();
    ok = x.randomize();
  endfunction
endclass

class StructOuter;
  rand AliasLeaf l;
  rand StructTrig t;
endclass

// Calls of other kinds by the holder's callbacks
class OriginHolder;
  rand Leaf a;
  rand bit [7:0] x;
  bit [7:0] free;
  int with_ok;
  int null_ok;
  function new;
    a = new;
  endfunction
  function void pre_randomize();
    with_ok = a.randomize() with {v > 8'd10;};
    if (std::randomize(free) != 1) $stop;
  endfunction
  function void post_randomize();
    null_ok = a.randomize(null);
  endfunction
endclass

module t;
  initial begin
    int res;
    begin
      automatic UserHolder h = new;
      h.in_pre = 1;
      h.in_post = 1;
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.nested_ok, 1);
      // The pre_randomize() call, the holder's call, the post_randomize() call
      `checkd(h.a.pre, 3);
      `checkd(h.a.post, 3);
    end
    begin
      automatic UserHolder h = new;
      h.in_pre = 1;
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.a.pre, 2);
      `checkd(h.a.post, 2);
    end
    begin
      automatic UserHolder h = new;
      h.in_post = 1;
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.a.pre, 2);
      `checkd(h.a.post, 2);
    end
    begin
      automatic CycHolder h = new;
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.a.pre, 2);
      `checkd(h.a.post, 2);
      // Free the objects holding each other
      h.a.b.a = null;
    end
    begin
      automatic WideCfg cfg = new;
      res = cfg.randomize();
      `checkd(res, 1);
      foreach (cfg.subs[i]) begin
        `checkd(cfg.subs[i].pre, 2);
        `checkd(cfg.subs[i].post, 2);
      end
    end
    begin
      automatic SelfCaller s = new;
      s.from_pre = 1;
      res = s.randomize();
      `checkd(res, 1);
      `checkd(s.nested_ok, 1);
      `checkd(s.pre, 3);
      `checkd(s.post, 3);
      s.from_pre = 0;
      res = s.randomize();
      `checkd(res, 1);
      `checkd(s.nested_ok, 1);
      `checkd(s.pre, 6);
      `checkd(s.post, 6);
    end
    begin
      automatic MarkH h = new;
      automatic MarkA a = new;
      h.a = a;
      a.h = h;
      res = h.randomize();
      `checkd(res, 1);
      // The holder's call and the object's own call; the holder's call from the object's
      // pre_randomize() joins the object
      `checkd(a.pre, 2);
      `checkd(a.post, 2);
      `checkd(h.pre, 2);
      a.h = null;
    end
    begin
      automatic JoinA a = new;
      a.b = new;
      a.b.a = a;
      res = a.randomize();
      `checkd(res, 1);
      // The walk of b's call joins a, in progress: a's callbacks run once, for its own call;
      // b's run for its own call and again for a's call, as a member of a
      `checkd(a.pre, 1);
      `checkd(a.post, 1);
      `checkd(a.b.pre, 2);
      `checkd(a.b.post, 2);
      // Whichever call chooses the values, the constraints of both hold
      `checkd(a.v < 8'd50, 1'b1);
      `checkd(a.b.v > 8'd100 && a.b.v > a.v, 1'b1);
      // Free the objects holding each other
      a.b.a = null;
    end
    begin
      automatic DeepH h = new;
      h.a = new;
      h.a.h = h;
      res = h.a.randomize();
      `checkd(res, 1);
      // 1 + 2 own calls at depth 1 + 4 at depth 2; the holder calls join the object
      `checkd(h.a.pres, 7);
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.a.pres, 14);
      h.a.h = null;
    end
    begin
      automatic SibTop top = new;
      automatic SibLeaf l = new;
      top.f = new;
      top.w = new;
      top.w.h = new;
      top.f.l = l;
      top.w.h.l = l;
      top.direct = l;
      res = top.randomize();
      `checkd(res, 1);
      `checkd(top.f.ok, 0);
      `checkd(top.w.ok, 1);
      // The failed call's pre, the walk's pre and post, the outer call's pre and post
      `checkd(l.pre, 3);
      `checkd(l.post, 2);
      `checkd(l.v < 100, 1'b1);
    end
    begin
      automatic FrameOuter o = new;
      automatic AliasLeaf l = new;
      o.l = l;
      o.t = new;
      o.t.y = new;
      o.t.y.own = new;
      o.t.y.s.s1 = new;
      o.t.y.s.s2 = new;
      o.t.y.s.s1.l = l;
      o.t.y.s.s2.l = l;
      res = o.randomize();
      `checkd(res, 1);
      `checkd(o.t.ok, 1);
      `checkd(l.pre, 2);
      `checkd(l.post, 2);
    end
    begin
      automatic StructOuter o = new;
      automatic StructOnly x = new;
      automatic AliasLeaf l = new;
      automatic AliasLeaf l2 = new;
      o.l = l;
      o.t = new;
      o.t.x = new;
      o.t.x.s.s1 = new;
      o.t.x.s.s2 = new;
      o.t.x.s.s1.l = l;
      o.t.x.s.s2.l = l;
      res = o.randomize();
      `checkd(res, 1);
      `checkd(o.t.ok, 1);
      `checkd(l.pre, 2);
      `checkd(l.post, 2);
      `checkd(l.v < 60, 1'b1);
      x.s.s1 = new;
      x.s.s2 = new;
      x.s.s1.l = l2;
      x.s.s2.l = l2;
      res = x.randomize();
      `checkd(res, 1);
      `checkd(l2.pre, 1);
      `checkd(l2.post, 1);
    end
    for (int phase = 0; phase < 2; ++phase) begin
      for (int paths = 1; paths <= 2; ++paths) begin
        automatic AliasHolder h = new;
        h.first = new;
        h.trigger = new;
        h.trigger.leaf = h.first;
        h.trigger.in_post = phase == 1;
        if (paths == 2) h.last = h.first;
        res = h.randomize();
        `checkd(res, 1);
        `checkd(h.trigger.calls, 1);
        `checkd(h.first.pre, 2);
        `checkd(h.first.post, 2);
        `checkd(h.first.v < 7'd60, 1'b1);
      end
    end
    begin
      // The nested call succeeds, the holder's call fails: what the nested call did is kept
      automatic UserHolder h = new;
      h.in_pre = 1;
      res = h.randomize() with {x != x;};
      `checkd(res, 0);
      `checkd(h.nested_ok, 1);
      `checkd(h.a.pre, 2);
      `checkd(h.a.post, 1);
      // A later call runs normally
      h.in_pre = 0;
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.a.pre, 3);
      `checkd(h.a.post, 2);
    end
    begin
      // The nested call fails: no post_randomize() for it, its values are kept, the holder's
      // call randomizes the member again and fails too
      automatic UserHolder h = new;
      h.in_pre = 1;
      h.a.bad = 1;
      h.a.v = 8'd77;
      res = h.randomize();
      `checkd(res, 0);
      `checkd(h.nested_ok, 0);
      `checkd(h.a.v, 77);
      `checkd(h.a.post, 0);
      h.a.bad = 0;
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.nested_ok, 1);
    end
    begin
      automatic OriginHolder h = new;
      res = h.randomize();
      `checkd(res, 1);
      `checkd(h.with_ok, 1);
      `checkd(h.null_ok, 1);
      `checkd(h.a.pre >= 2, 1'b1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
