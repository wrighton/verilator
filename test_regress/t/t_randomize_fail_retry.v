// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A sequence retrying randomize() with until it succeeds, reading the object after each failed
// call: a failed call leaves the random variables, also those of its member objects and the
// cycles of its randc variables, static ones too, keeps what pre_randomize() set, and calls no
// post_randomize() (IEEE 1800-2023 18.4.2, 18.6.1, 18.6.3)

typedef class Request;

class Payload;
  rand bit [7:0] data[4];
  randc bit [1:0] tag;
  static randc bit [1:0] stag;
  int pres;
  int posts;
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

// Fails its own randomize() while bad is set
class Gate;
  rand bit [7:0] v;
  bit bad;
  constraint c {bad -> v == 8'd1 && v == 8'd2;}
endclass

typedef class Watch;

// With Watch, a cycle of rand handles the request reaches through a member object
class Probe;
  rand Watch w;
  Request req;
endclass

class Watch;
  rand Probe p;
  int pres;
  int posts;
  function void pre_randomize();
    ++pres;
    if (p != null && p.req != null) p.req.watched = p.req.watched + 1;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

class Holder;
  rand Probe p;
endclass

// Points back at the request, so the two form a cycle of rand handles
class Tracker;
  rand Request req;
  int pres;
  function void pre_randomize();
    ++pres;
    if (req != null) req.attempts = req.attempts + 1;
  endfunction
endclass

class Request;
  rand bit [31:0] addr;
  rand bit [7:0] len;
  randc bit [1:0] id;
  rand Payload payload;
  rand Tracker tracker;
  rand Holder holder;
  // Randomized after the others, so it fails after they succeeded
  rand Gate gate;
  bit [31:0] lo;
  bit [31:0] hi;
  int attempts;
  int watched;
  int pres;
  constraint c {
    addr inside {[lo : hi]};
    len > 0;
  }
  function new;
    payload = new;
    gate = new;
    tracker = new;
    tracker.req = this;
    holder = new;
    holder.p = new;
    holder.p.req = this;
    holder.p.w = new;
    holder.p.w.p = holder.p;
  endfunction
  function void pre_randomize();
    ++pres;
  endfunction
endclass

// The post_randomize() of an object of a cycle detaches the member object after it, which is
// left with no copy taken, so its own randomize() runs its post_randomize()
class Later;
  rand bit [7:0] v;
  int posts;
  function void post_randomize();
    ++posts;
  endfunction
endclass

typedef class Detacher;
typedef class DetachB;

class DetachA;
  rand DetachB b;
  Detacher h;
  function void post_randomize();
    if (h != null) h.later = null;
  endfunction
endclass

class DetachB;
  rand DetachA a;
endclass

class Detacher;
  rand DetachA a;
  rand Later later;
  function new;
    a = new;
    a.b = new;
    a.b.a = a;
    a.h = this;
    later = new;
  endfunction
endclass

// The post_randomize() of an object of a cycle randomizes, and fails, another object sharing a
// static randc cycle with the object holding it, so the cycle is the one the holder left
class Cyc;
  static randc bit [1:0] s;
endclass

class CycFail;
  rand Cyc c;
  rand Gate g;
  function new;
    c = new;
    g = new;
    g.bad = 1;
  endfunction
endclass

typedef class NestB;

class NestA;
  rand NestB b;
  CycFail other;
  int fails;
  function void post_randomize();
    if (other != null && other.randomize() == 0) ++fails;
  endfunction
endclass

class NestB;
  rand NestA a;
endclass

class NestHolder;
  rand Cyc c;
  rand NestA a;
  function new;
    c = new;
    a = new;
    a.b = new;
    a.b.a = a;
    a.other = new;
  endfunction
endclass

// A user call of randomize() of a member object of a cycle, from pre_randomize() or
// post_randomize() of the object holding it, calls the member's post_randomize() before it
// returns
typedef class UserB;

class UserA;
  rand UserB b;
  rand bit [7:0] v;
  int posts;
  function void post_randomize();
    ++posts;
  endfunction
endclass

class UserB;
  rand UserA a;
endclass

class UserHolder;
  rand UserA a;
  rand bit [7:0] x;
  int pre_posts;
  int post_posts;
  function new;
    a = new;
    a.b = new;
    a.b.a = a;
  endfunction
  function void pre_randomize();
    int posts;
    posts = a.posts;
    if (a.randomize() != 0) pre_posts = a.posts - posts;
  endfunction
  function void post_randomize();
    int posts;
    posts = a.posts;
    if (a.randomize() != 0) post_posts = a.posts - posts;
  endfunction
endclass

// An object held through a rand member of an unpacked struct, whose post_randomize() runs once
// when the call succeeds
class Leaf;
  rand bit [7:0] v;
  int posts;
  function void post_randomize();
    ++posts;
  endfunction
endclass

typedef struct {
  rand Leaf child;
  rand bit [7:0] tag;
} bundle_t;

class Bundled;
  rand bundle_t bundle;
  rand bit [7:0] x;
  bit bad;
  constraint c {bad -> x == 8'd1 && x == 8'd2;}
  function new;
    bundle.child = new;
  endfunction
endclass

// The pre_randomize() of an object put in place of one the pre-randomize phase already reached
// runs after the copies; there it randomizes, and fails, another object sharing a static randc
// cycle with the object holding it, which leaves that cycle as the holder left it
typedef class LateHolder;

class LateLink;
  rand LateHolder back;
  CycFail other;
  function void pre_randomize();
    if (other != null) void'(other.randomize());
  endfunction
endclass

class Replacer;
  LateHolder up;
  CycFail other;
  function void pre_randomize();
    if (up == null) return;
    up.link = new;
    up.link.back = up;
    up.link.other = other;
  endfunction
endclass

class LateHolder;
  rand Cyc c;
  rand Replacer replacer;
  rand LateLink link;
  function new;
    c = new;
    replacer = new;
    replacer.up = this;
    replacer.other = new;
    link = new;
    link.back = this;
  endfunction
endclass

// A base-typed handle of a cycle holding an object of a derived class, randomized by the walk
// of the object holding it
typedef class WalkB;

class WalkA;
  rand WalkB b;
  int posts;
  function void post_randomize();
    ++posts;
  endfunction
endclass

class WalkDerived extends WalkA;
  int derived_posts;
  function void post_randomize();
    super.post_randomize();
    ++derived_posts;
  endfunction
endclass

class WalkB;
  rand WalkA a;
endclass

// With an object held through a struct, randomized by its own randomize(), and handles whose
// randomization is skipped, as null or with rand_mode() off
class WalkHolder;
  rand WalkA a;
  rand bundle_t bundle;
  rand WalkA none;
  rand WalkA off;
  rand Gate g;
  function new;
    WalkDerived d;
    d = new;
    a = d;
    a.b = new;
    a.b.a = a;
    bundle.child = new;
    off = new;
    off.b = new;
    off.b.a = off;
    off.rand_mode(0);
    g = new;
  endfunction
endclass

// An object of a cycle held by a rand handle and, through an interface class handle, by an
// element of an array
interface class AliasIf;
  pure virtual function int id();
endclass

typedef class AliasPartner;

class AliasNode implements AliasIf;
  rand AliasPartner p;
  rand bit [7:0] v;
  int pres;
  int posts;
  virtual function int id();
    return 1;
  endfunction
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

class AliasPartner;
  rand AliasNode n;
endclass

class AliasHolder;
  rand AliasNode selected;
  rand AliasIf other[1];
  rand Gate g;
  function new;
    selected = new;
    selected.p = new;
    selected.p.n = selected;
    other[0] = selected;
    g = new;
  endfunction
endclass

// The pre_randomize() of a later member object puts a new object of a cycle in place of an earlier
// one, whose pre_randomize() sets an input of the constraints of the object holding them
typedef class SwapTx;

class SwapLink;
  rand SwapTx back;
  rand bit [7:0] v;
  int pres;
  int posts;
  bit fresh;
  function void post_randomize();
    ++posts;
  endfunction
  function void pre_randomize();
    ++pres;
    if (back != null) begin
      back.expected = fresh ? 8'd22 : 8'd11;
      if (fresh) back.y = 8'd77;
    end
  endfunction
endclass

class SwapOther;
  SwapTx up;
  bit replace;
  function void pre_randomize();
    if (replace && up != null) begin
      replace = 0;
      up.link = new;
      up.link.fresh = 1;
      up.link.back = up;
    end
  endfunction
endclass

class SwapTx;
  rand SwapLink link;
  rand SwapOther other;
  rand bit [7:0] x;
  rand bit [7:0] y;
  bit [7:0] expected;
  bit bad;
  constraint c {
    x == expected;
    bad -> x == 1 && x == 2;
  }
  function new;
    link = new;
    link.back = this;
    other = new;
    other.up = this;
  endfunction
endclass

// The post_randomize() of a member object of a cycle puts another in its own place, which is not
// randomized, as the call reached the handle
typedef class SelfB;

class SelfA;
  rand bit [3:0] a;
  rand SelfB b;
  int posts;
  function void post_randomize();
    ++posts;
  endfunction
endclass

class SelfB;
  rand bit [3:0] v;
  rand SelfA back;
  int posts;
  int gen;
  static int made = 0;
  function void post_randomize();
    ++posts;
    if (back != null && made < 50) begin
      SelfB nb;
      nb = new;
      ++made;
      nb.back = back;
      nb.gen = gen + 1;
      back.b = nb;
    end
  endfunction
endclass

// The post_randomize() of an earlier member object of a cycle flips the rand_mode() of elements of
// an array of objects of a cycle
typedef class FlipHolder;

class FlipB;
  rand FlipHolder h;
  rand bit [7:0] v;
  int pres;
  int posts;
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

class FlipA;
  rand FlipHolder h;
  function void post_randomize();
    if (h != null && h.flip) begin
      h.flip = 0;
      h.bs[0].rand_mode(0);
      h.bs[1].rand_mode(1);
    end
  endfunction
endclass

class FlipHolder;
  rand FlipA a;
  rand FlipB bs[2];
  bit flip;
  function new;
    a = new;
    a.h = this;
    foreach (bs[i]) begin
      bs[i] = new;
      bs[i].h = this;
    end
  endfunction
endclass

// The post_randomize() of an earlier member object of a cycle makes a randomize() with of the
// object holding them that fails: the later one still has its post_randomize() called
typedef class NfHolder;

class NfB;
  rand NfHolder h;
  rand bit [7:0] v;
  int pres;
  int posts;
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

class NfA;
  rand NfHolder h;
  int nested;
  function void post_randomize();
    if (h != null && h.do_nested) begin
      h.do_nested = 0;
      nested = h.randomize() with {x == 8'd1 && x == 8'd2;};
    end
  endfunction
endclass

class NfHolder;
  rand NfA a;
  rand NfB b;
  rand bit [7:0] x;
  bit do_nested;
  function new;
    a = new;
    a.h = this;
    b = new;
    b.h = this;
  endfunction
endclass

// The same, with the later member object holding an object of a cycle of its own, whose post phase
// is left to the later one's
typedef class DnB;

class DnC;
  rand DnB back;
  rand bit [7:0] v;
  int pres;
  int posts;
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

typedef class DnHolder;

class DnB;
  rand DnHolder h;
  rand DnC c;
  int posts;
  function void post_randomize();
    ++posts;
  endfunction
endclass

class DnA;
  rand DnHolder h;
  int nested;
  function void post_randomize();
    if (h != null && h.do_nested) begin
      h.do_nested = 0;
      nested = h.randomize() with {x == 8'd1 && x == 8'd2;};
    end
  endfunction
endclass

class DnHolder;
  rand DnA a;
  rand DnB b;
  rand bit [7:0] x;
  bit do_nested;
  function new;
    a = new;
    a.h = this;
    b = new;
    b.h = this;
    b.c = new;
    b.c.back = b;
  endfunction
endclass

// A failing call whose late pre_randomize() puts another object in place of a member object of a
// cycle the call already randomized: the call assigns back the values of the object it copied,
// and keeps none of its objects alive
typedef class DtTop;
typedef class DtBranch;
typedef class DtB;

class DtC;
  rand DtB back;
  rand bit [6:0] v;
endclass

class DtB;
  rand DtC child;
  rand bit [6:0] v;
  constraint c {v == 7'd13;}
  function new;
    child = new;
    child.back = this;
  endfunction
endclass

class DtLeaf;
  rand DtBranch back;
  DtTop owner;
  bit change;
  function void pre_randomize();
    if (change) owner.b = new;
  endfunction
endclass

class DtBranch;
  rand DtLeaf leaf;
endclass

class DtChange;
  DtTop owner;
  function void pre_randomize();
    owner.branch.leaf = new;
    owner.branch.leaf.back = owner.branch;
    owner.branch.leaf.owner = owner;
    owner.branch.leaf.change = 1;
  endfunction
endclass

class DtGate;
  rand bit [6:0] v;
  bit bad = 1;
  constraint c {bad -> v == 7'd1 && v == 7'd2;}
endclass

class DtTop;
  rand DtB b;
  rand DtBranch branch;
  rand DtChange change;
  rand DtGate gate;
  function new;
    b = new;
    branch = new;
    branch.leaf = new;
    branch.leaf.back = branch;
    change = new;
    change.owner = this;
    gate = new;
  endfunction
endclass

// A randomize() with fails after a member object of a cycle was randomized
typedef class WithFailHolder;

class WithFailB;
  rand WithFailHolder h;
  rand bit [7:0] v;
  int pres;
  int posts;
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

class WithFailHolder;
  rand WithFailB b;
  rand Gate g;
  rand bit [7:0] x;
  function new;
    b = new;
    b.h = this;
    g = new;
    g.bad = 1;
  endfunction
endclass

// The post_randomize() of an earlier member object of a cycle turns off rand_mode() of a later
// one, or puts in its place one the call already randomized
typedef class PostHolder;

class PostB;
  rand PostHolder h;
  rand bit [7:0] v;
  int pres;
  int posts;
  function void pre_randomize();
    ++pres;
  endfunction
  function void post_randomize();
    ++posts;
  endfunction
endclass

class PostA;
  rand PostHolder h;
  function void post_randomize();
    if (h == null) return;
    if (h.mode_off) h.b.rand_mode(0);
    if (h.alias_c) h.b = h.c;
    h.mode_off = 0;
    h.alias_c = 0;
  endfunction
endclass

class PostHolder;
  rand PostA a;
  rand PostB b;
  rand PostB c;
  bit mode_off;
  bit alias_c;
  function new;
    a = new;
    a.h = this;
    b = new;
    b.h = this;
    c = new;
    c.h = this;
  endfunction
endclass

// A nested randomize() failing from a late pre_randomize(), on objects sharing static randc
// cycles with calls of user code in between
typedef class NcTx;

class NcDraw;
  static randc bit [1:0] s;
  static randc bit [1:0] a[3:1];
endclass

class NcFailing;
  rand NcDraw d;
  rand Gate g;
  function new;
    d = new;
    g = new;
    g.bad = 1;
  endfunction
endclass

class NcLink;
  rand NcTx back;
  NcFailing inner;
  int result = 99;
  function void pre_randomize();
    if (inner != null) result = inner.randomize();
  endfunction
endclass

class NcReplacer;
  NcTx up;
  NcFailing inner;
  function void pre_randomize();
    up.link = new;
    up.link.back = up;
    up.link.inner = inner;
  endfunction
endclass

class NcTx;
  rand NcDraw d;
  rand NcLink link;
  rand NcReplacer replacer;
  function new;
    d = new;
    link = new;
    link.back = this;
    replacer = new;
    replacer.up = this;
    replacer.inner = new;
  endfunction
endclass

// The post_randomize() of an earlier member object of a cycle puts another object in place of a
// later one after the solve: the later one's post_randomize() still runs, and the one put in its
// place is not randomized
typedef class SwapHolder;

class SwapLog;
  static string s;
endclass

class SwapB;
  rand SwapHolder h;
  rand bit [7:0] v;
  int pres;
  int posts;
  string tag;
  function void pre_randomize();
    ++pres;
    SwapLog::s = {SwapLog::s, tag, "<"};
  endfunction
  function void post_randomize();
    ++posts;
    SwapLog::s = {SwapLog::s, tag, ">"};
  endfunction
endclass

class SwapA;
  rand SwapHolder h;
  function void post_randomize();
    SwapLog::s = {SwapLog::s, "A>"};
    if (h != null && h.swap) begin
      h.swap = 0;
      h.b = new;
      h.b.tag = "R";
      h.b.h = h;
    end
    // In an array of handles, one put in place of an element is not randomized
    if (h != null && h.swap_elem) begin
      h.swap_elem = 0;
      h.bs[0] = new;
      h.bs[0].tag = "E";
      h.bs[0].h = h;
    end
  endfunction
endclass

class SwapHolder;
  rand SwapA a;
  rand SwapB b;
  rand SwapB bs[1];
  bit swap;
  bit swap_elem;
  bit [7:0] seen;
  function new;
    a = new;
    a.h = this;
    b = new;
    b.h = this;
    b.tag = "O";
    bs[0] = new;
    bs[0].h = this;
    bs[0].tag = "P";
  endfunction
  function void post_randomize();
    SwapLog::s = {SwapLog::s, "H>"};
    seen = b.v;
  endfunction
endclass

module t;
  initial begin
    Request r;
    bit [31:0] addr;
    bit [7:0] len;
    bit [1:0] tag;
    bit [7:0] data0;
    bit [1:0] ids[$];
    bit [1:0] tags[$];
    bit [1:0] stags[$];
    int ok;
    int tries;
    r = new;
    for (int i = 0; i < 8; ++i) begin
      tries = 0;
      // The first attempts pick a range the request cannot fit in
      r.lo = 32'h100;
      r.hi = 32'h1ff;
      r.addr = 32'h55;
      r.len = 8'd3;
      r.payload.data[0] = 8'h77;
      addr = r.addr;
      len = r.len;
      tag = r.payload.tag;
      data0 = r.payload.data[0];
      do begin
        // The second and third attempts fail in the member object randomized last
        r.gate.bad = tries == 1 || tries == 2;
        ok = r.randomize() with {
          len <= 8'd16;
          addr + 32'(len) <= hi + 1;
          tries < 1 -> addr < lo;
        };
        ++tries;
        if (ok == 0) begin
          // Read after the failed call, as a sequence checking for overlaps does
          `checkd(r.addr, addr);
          `checkd(r.len, len);
          `checkd(r.payload.tag, tag);
          `checkd(r.payload.data[0], data0);
        end
      end while (ok == 0 && tries < 10);
      `checkd(ok, 1);
      `checkd(tries, 4);
      `checkd(r.addr >= r.lo && r.addr + 32'(r.len) <= r.hi + 1, 1);
      ids.push_back(r.id);
      tags.push_back(r.payload.tag);
      stags.push_back(Payload::stag);
      // Each attempt calls each pre_randomize() once, each success each post_randomize() once
      `checkd(r.pres, 4 * (i + 1));
      `checkd(r.tracker.pres, 4 * (i + 1));
      `checkd(r.attempts, 4 * (i + 1));
      `checkd(r.watched, 4 * (i + 1));
      `checkd(r.holder.p.w.pres, 4 * (i + 1));
      `checkd(r.payload.pres, 4 * (i + 1));
      `checkd(r.payload.posts, i + 1);
      `checkd(r.holder.p.w.posts, i + 1);
    end
    // The failed attempts take no value of the randc cycles
    for (int i = 0; i < 8; i += 4) begin
      for (int j = i; j < i + 4; ++j) begin
        for (int k = j + 1; k < i + 4; ++k) begin
          `checkd(ids[j] == ids[k], 0);
          `checkd(tags[j] == tags[k], 0);
          `checkd(stags[j] == stags[k], 0);
        end
      end
    end

    begin
      Detacher d;
      Later l;
      int posts;
      d = new;
      l = d.later;
      ok = d.randomize();
      `checkd(ok, 1);
      `checkd(d.later == null, 1);
      posts = l.posts;
      ok = l.randomize();
      `checkd(ok, 1);
      `checkd(l.posts, posts + 1);
      d.a.b.a = null;
      d.a.h = null;
    end

    begin
      NestHolder nh;
      bit [1:0] cycs[$];
      nh = new;
      for (int i = 0; i < 48; ++i) begin
        ok = nh.randomize();
        `checkd(ok, 1);
        cycs.push_back(Cyc::s);
      end
      `checkd(nh.a.fails, 48);
      for (int i = 0; i < 48; i += 4) begin
        for (int j = i; j < i + 4; ++j) begin
          for (int k = j + 1; k < i + 4; ++k) `checkd(cycs[j] == cycs[k], 0);
        end
      end
      nh.a.b.a = null;
    end

    begin
      UserHolder uh;
      uh = new;
      ok = uh.randomize();
      `checkd(ok, 1);
      `checkd(uh.pre_posts, 1);
      `checkd(uh.post_posts, 1);
      uh.a.b.a = null;
    end

    begin
      Bundled b;
      b = new;
      ok = b.randomize();
      `checkd(ok, 1);
      `checkd(b.bundle.child.posts, 1);
      b.bad = 1;
      ok = b.randomize();
      `checkd(ok, 0);
      `checkd(b.bundle.child.posts, 1);
    end

    begin
      LateHolder lh;
      bit [1:0] cycs[$];
      lh = new;
      for (int i = 0; i < 48; ++i) begin
        ok = lh.randomize();
        `checkd(ok, 1);
        cycs.push_back(Cyc::s);
      end
      for (int i = 0; i < 48; i += 4) begin
        for (int j = i; j < i + 4; ++j) begin
          for (int k = j + 1; k < i + 4; ++k) `checkd(cycs[j] == cycs[k], 0);
        end
      end
      lh.link.back = null;
      lh.replacer.up = null;
    end

    begin
      WalkHolder wh;
      WalkDerived wd;
      wh = new;
      $cast(wd, wh.a);
      ok = wh.randomize();
      `checkd(ok, 1);
      `checkd(wd.posts, 1);
      `checkd(wd.derived_posts, 1);
      `checkd(wh.bundle.child.posts, 1);
      wh.g.bad = 1;
      ok = wh.randomize();
      `checkd(ok, 0);
      `checkd(wd.derived_posts, 1);
      wh.g.bad = 0;
      // The skipped calls leave no origin to a call by user code, which runs its post phase
      ok = wh.randomize();
      `checkd(ok, 1);
      `checkd(wh.off.posts, 0);
      ok = wh.off.randomize();
      `checkd(ok, 1);
      `checkd(wh.off.posts, 1);
      ok = wd.randomize();
      `checkd(ok, 1);
      `checkd(wd.derived_posts, 3);
      wh.a.b.a = null;
      wh.off.b.a = null;
    end

    begin
      SwapHolder sh;
      SwapB orig;
      sh = new;
      orig = sh.b;
      sh.swap = 1;
      SwapLog::s = "";
      ok = sh.randomize();
      `checkd(ok, 1);
      `checkd(orig.pres, 1);
      `checkd(orig.posts, 1);
      `checkd(sh.b.pres, 0);
      `checkd(sh.b.posts, 0);
      `checkd(sh.b.v, 0);
      `checks(SwapLog::s, "O<P<A>O>P>H>");
      `checkd(sh.seen, 0);
      orig.h = null;
      orig = sh.bs[0];
      sh.swap_elem = 1;
      SwapLog::s = "";
      ok = sh.randomize();
      `checkd(ok, 1);
      `checkd(orig.pres, 2);
      `checkd(orig.posts, 2);
      `checkd(sh.bs[0].pres, 0);
      `checkd(sh.bs[0].posts, 0);
      `checks(SwapLog::s, "R<P<A>R>P>H>");
      sh.a.h = null;
      sh.b.h = null;
      sh.bs[0].h = null;
      orig.h = null;
    end

    begin
      AliasHolder ah;
      ah = new;
      ok = ah.randomize();
      `checkd(ok, 1);
      `checkd(ah.selected.pres, 1);
      `checkd(ah.selected.posts, 1);
      ah.g.bad = 1;
      ok = ah.randomize();
      `checkd(ok, 0);
      `checkd(ah.selected.pres, 2);
      `checkd(ah.selected.posts, 1);
      ah.selected.p.n = null;
    end

    begin
      FlipHolder fh;
      fh = new;
      fh.bs[1].rand_mode(0);
      fh.flip = 1;
      ok = fh.randomize();
      `checkd(ok, 1);
      `checkd(fh.bs[0].pres, 1);
      `checkd(fh.bs[0].posts, 1);
      `checkd(fh.bs[1].pres, 0);
      `checkd(fh.bs[1].posts, 0);
      fh.a.h = null;
      foreach (fh.bs[i]) fh.bs[i].h = null;
    end

    begin
      NfHolder nh;
      nh = new;
      nh.do_nested = 1;
      ok = nh.randomize();
      `checkd(ok, 1);
      `checkd(nh.a.nested, 0);
      `checkd(nh.b.pres, 1);
      `checkd(nh.b.posts, 1);
      ok = nh.randomize();
      `checkd(ok, 1);
      `checkd(nh.b.pres, 2);
      `checkd(nh.b.posts, 2);
      nh.a.h = null;
      nh.b.h = null;
    end

    begin
      DtTop dt;
      DtB oldB;
      dt = new;
      oldB = dt.b;
      oldB.v = 7'd5;
      ok = dt.randomize();
      `checkd(ok, 0);
      `checkd(dt.b != oldB, 1);
      `checkd(oldB.v, 5);
      dt.branch.leaf.back = null;
      dt.branch.leaf.owner = null;
      dt.change.owner = null;
      oldB.child.back = null;
      oldB.child = null;
      dt.b.child.back = null;
    end

    begin
      DnHolder dh;
      dh = new;
      dh.do_nested = 1;
      ok = dh.randomize();
      `checkd(ok, 1);
      `checkd(dh.a.nested, 0);
      `checkd(dh.b.posts, 1);
      `checkd(dh.b.c.pres, 1);
      `checkd(dh.b.c.posts, 1);
      ok = dh.randomize();
      `checkd(ok, 1);
      `checkd(dh.b.c.pres, 2);
      `checkd(dh.b.c.posts, 2);
      dh.a.h = null;
      dh.b.h = null;
      dh.b.c.back = null;
    end

    begin
      WithFailHolder wfh;
      WithFailB wfb;
      wfh = new;
      wfb = wfh.b;
      ok = wfh.randomize() with {x < 10;};
      `checkd(ok, 0);
      `checkd(wfb.pres, 1);
      `checkd(wfb.posts, 0);
      wfb.h = null;
    end

    begin
      SwapTx st;
      SwapLink old;
      st = new;
      old = st.link;
      st.other.replace = 1;
      ok = st.randomize();
      `checkd(ok, 1);
      `checkd(st.x, 22);
      `checkd(st.link.pres, 1);
      `checkd(old.pres, 1);
      // The object put in place is the one randomized, so has its post_randomize() called, and
      // not the one replaced
      `checkd(st.link.posts, 1);
      `checkd(old.posts, 0);
      old.back = null;
      old = st.link;
      st.other.replace = 1;
      st.bad = 1;
      st.x = 5;
      st.y = 5;
      ok = st.randomize();
      `checkd(ok, 0);
      `checkd(st.x, 5);
      `checkd(st.y, 77);
      `checkd(st.link.pres, 1);
      `checkd(old.pres, 2);
      old.back = null;
      st.link.back = null;
      st.other.up = null;
    end

    begin
      SelfA sa;
      SelfB first;
      sa = new;
      sa.b = new;
      sa.b.back = sa;
      first = sa.b;
      repeat (3) begin
        SelfB cur;
        cur = sa.b;
        ok = sa.randomize();
        `checkd(ok, 1);
        cur.back = null;
      end
      `checkd(SelfB::made, 3);
      `checkd(sa.posts, 3);
      `checkd(sa.b.gen, 3);
      `checkd(sa.b.posts, 0);
      `checkd(first.posts, 1);
      sa.b.back = null;
    end

    begin
      PostHolder ph;
      PostB b;
      ph = new;
      b = ph.b;
      ph.mode_off = 1;
      ok = ph.randomize();
      `checkd(ok, 1);
      `checkd(b.pres, 1);
      `checkd(b.posts, 1);
      ph.b.rand_mode(1);
      ph.alias_c = 1;
      ok = ph.randomize();
      `checkd(ok, 1);
      `checkd(b.pres, 2);
      `checkd(b.posts, 2);
      `checkd(ph.b == ph.c, 1);
      `checkd(ph.c.pres, 2);
      `checkd(ph.c.posts, 2);
      ph.a.h = null;
      ph.c.h = null;
      b.h = null;
    end

    begin
      NcTx tx;
      NcDraw warm;
      bit [1:0] scalars[48];
      bit [1:0] elems[48];
      int inner_fails;
      tx = new;
      warm = new;
      for (int i = 0; i < 48; ++i) begin
        if (i % 4 == 1) begin
          NcLink old;
          old = tx.link;
          ok = tx.randomize();
          inner_fails += int'(tx.link.result == 0);
          old.back = null;
        end
        else begin
          ok = warm.randomize();
        end
        `checkd(ok, 1);
        scalars[i] = NcDraw::s;
        elems[i] = NcDraw::a[2];
      end
      `checkd(inner_fails, 12);
      for (int i = 0; i < 48; i += 4) begin
        for (int j = i; j < i + 4; ++j) begin
          for (int k = j + 1; k < i + 4; ++k) begin
            `checkd(scalars[j] == scalars[k], 0);
            `checkd(elems[j] == elems[k], 0);
          end
        end
      end
      tx.link.back = null;
      tx.replacer.up = null;
    end

    // No cycle of handles left, so the objects are freed
    r.tracker.req = null;
    r.holder.p.w.p = null;
    r.holder.p.req = null;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
