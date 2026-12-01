// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The sizes of the elements of an array of arrays, which a foreach over it constrains, are
// solved, and the elements resized to them (IEEE 1800-2023 18.4, 18.5.8.1)

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

typedef bit [6:0] row_t[];
typedef row_t rows_t[$];

class Sizes;
  rand bit [6:0] dd[][];
  constraint c {
    dd.size() == 2;
    foreach (dd[i]) dd[i].size() == 3;
  }
endclass

class Elems;
  rand bit [6:0] dd[][];
  constraint c {
    dd.size() == 2;
    foreach (dd[i]) dd[i].size() == 3;
    foreach (dd[i, j]) dd[i][j] > 5;
  }
endclass

// Only the sizes are constrained, and differ
class SizeOnly;
  rand int unsigned a2d[][];
  constraint c_a2d {
    a2d.size() == 5;
    foreach (a2d[i]) a2d[i].size() == i * 3 % 4 + 2;
  }
endclass

// The elements follow two variables solved before the array
class Cls;
  rand int lo;
  rand int hi;
  rand int arr[][];
  constraint c_bound {
    lo >= 5;
    hi <= 12;
    lo + 2 <= hi;
  }
  constraint c_size {
    arr.size() >= 2;
    arr.size() <= 3;
    foreach (arr[i]) {
      arr[i].size() >= 1;
      arr[i].size() <= 3;
    }
  }
  // Every element of every row, for the row's solved size, between lo and hi
  constraint c_elem {
    foreach (arr[i, j]) {
      arr[i][j] >= lo;
      arr[i][j] <= hi;
    }
  }
  constraint c_order {solve lo, hi before arr;}
endclass

class Typed;
  rand rows_t m;
  constraint c {
    m.size() == 2;
    foreach (m[i]) {
      m[i].size() == i + 1;
      foreach (m[i][j]) m[i][j] == 7'(j);
    }
  }
endclass

class Rnd;
  rand bit [6:0] m[][];
  constraint c {
    m.size() inside {[1 : 4]};
    foreach (m[i]) {
      m[i].size() inside {[1 : 4]};
      foreach (m[i][j]) m[i][j] == 7'(j + 1);
    }
  }
endclass

class PerIndex;
  rand bit [14:0] m[][];
  constraint c {
    m.size() == 4;
    foreach (m[i]) {
      m[i].size() == i;
      foreach (m[i][j]) m[i][j] == 15'(i * 10 + j);
    }
  }
endclass

// Of fixed-size arrays of arrays, of ranges from 0 either way
class Fixed;
  rand bit [6:0] up[3][];
  rand bit [6:0] down[2:0][$];
  rand bit [2:0] u[4][];
  constraint c {
    foreach (up[i]) {
      up[i].size() == i + 1;
      foreach (up[i][j]) up[i][j] == 7'(i * 10 + j);
    }
    foreach (down[i]) down[i].size() == 3 - i;
    foreach (u[i]) {
      u[i].size() inside {1, 2, 8};
      unique {u[i]};
    }
  }
endclass

// Of member objects, whose constraints are solved with those of the class holding them
class Held;
  rand bit en;
  rand bit [3:0] x;
  rand bit [2:0] f[3][];
  rand bit [6:0] d[][$];
  constraint c_f {
    foreach (f[i]) {
      if (en) f[i].size() inside {1, 2, 5};
      unique {f[i]};
    }
  }
  constraint c_d {
    d.size() == 2;
    foreach (d[i]) {
      d[i].size() == i + int'(x) % 3;
      foreach (d[i][j]) d[i][j] == 7'(x + j);
    }
  }
  function new();
    foreach (f[i]) f[i] = new[4];
  endfunction
endclass

class Holder;
  rand Held o;
  rand Held p;
  rand Held none;
  constraint c {
    o.x < 9;
    p.x != o.x;
    if (none != null) none.x == 1;
  }
  function new();
    o = new;
    p = new;
  endfunction
endclass

class HolderSub extends Holder;
  rand bit [3:0] y;
  constraint c_sub {
    y == o.x;
    foreach (o.f[i]) o.f[i].size() != 2;
  }
endclass

// The sizes of the rows are solved to make up the sum
class SizeSum;
  rand bit [7:0] arr[4][];
  constraint c {
    foreach (arr[i]) arr[i].size() >= 1 && arr[i].size() <= 5;
    arr.sum() with (int'(item.size())) == 13;
  }
endclass

// x is the largest size of a row
class SizeMax;
  rand bit [7:0] arr[3][$];
  rand int x;
  constraint c {
    foreach (arr[i]) arr[i].size() >= 2 && arr[i].size() <= 6 && arr[i].size() <= x;
    arr.or() with (item.size() == x);
  }
endclass

// The holder of the object reads the sizes of its rows too
class SizeMaxHolder;
  rand SizeMax sub;
  constraint c {sub.arr.sum() with (int'(item.size())) == 12;}
  function new;
    sub = new;
  endfunction
endclass

// Held through two class handles
class DeepIn;
  rand bit [2:0] f[][];
  constraint c_own {f.size() == 2;}
endclass
class DeepMid;
  rand DeepIn tx;
  function new();
    tx = new;
  endfunction
endclass
class DeepTop;
  rand DeepMid md;
  constraint c_top {foreach (md.tx.f[i]) md.tx.f[i].size() == i + 2;}
  function new();
    md = new;
  endfunction
endclass

// A constraint overriding one of a base class, which is then not in force
class SizeBase;
  rand bit [2:0] m[][];
  constraint c_m {
    m.size() == 2;
    foreach (m[i]) m[i].size() == 1;
  }
endclass
class SizeOverride extends SizeBase;
  constraint c_m {
    m.size() == 2;
    foreach (m[i]) m[i].size() == 3;
  }
endclass

// Of the last element of a queue of queues, which keeps its size
class Back;
  rand bit [3:0] q[$][$];
  rand bit [3:0] x;
  constraint c {x inside {q[$]};}
  function new();
    q = '{'{1, 2}, '{3, 4, 5}};
  endfunction
endclass

// Reducing elements of elements of a fixed-size array, which keep their sizes
class Deep;
  rand bit [3:0] g[2][3][];
  constraint c {foreach (g[i, j]) g[i][j].sum() with (int'(item)) <= 7;}
  function new();
    foreach (g[i, j]) g[i][j] = new[i + j + 1];
  endfunction
endclass

// Constrained only through the sizes of its elements
class Procedural;
  rand bit [6:0] m[][];
  constraint c {foreach (m[i]) m[i].size() == i + 1;}
  function new();
    m = new[3];
  endfunction
endclass

class Queues;
  rand bit [6:0] q[$][$];
  rand bit [2:0] n;
  constraint c {
    q.size() == 3;
    n inside {[1 : 3]};
    foreach (q[i]) {
      q[i].size() == int'(n) + i;
      foreach (q[i][j]) q[i][j] == 7'(i + j);
    }
  }
endclass

class Params;
  int lanes = 3;
endclass

// Several arrays, each sized by a member and its elements by a member of a member object
class Lanes;
  Params p;
  int ports = 2;
  rand int unsigned a0[][];
  rand int unsigned a1[][];
  rand bit [6:0] a2[$][];
  rand bit [2:0] n;
  constraint c0 {
    a0.size() == ports;
    foreach (a0[i]) a0[i].size() == p.lanes;
  }
  constraint c1 {
    a1.size() == int'(n);
    n inside {[1 : 3]};
    foreach (a1[i]) a1[i].size() == p.lanes;
  }
  constraint c2 {
    a2.size() == ports + 1;
    foreach (a2[i]) a2[i].size() == p.lanes - 1;
  }
  function new();
    p = new;
  endfunction
endclass

class Base;
  rand bit [6:0] m[][];
  constraint cb {
    m.size() == 2;
    foreach (m[i]) m[i].size() == 2;
  }
endclass

class Derived extends Base;
  rand bit [6:0] y;
  constraint cd {foreach (m[i, j]) m[i][j] == y;}
endclass

// Element sizes some of which the elements cannot be solved with
class Excluded;
  rand bit [3:0] m[][];
  rand bit [3:0] k;
  constraint c {
    m.size() == 2;
    k inside {[1 : 3]};
    foreach (m[i]) {
      m[i].size() == int'(k);
      foreach (m[i][j]) int'(m[i][j]) == 20 - int'(k) * 4;
    }
  }
endclass

class Guarded;
  rand bit [6:0] m[][];
  int mode;
  rand bit g;
  constraint c {
    m.size() == 3;
    foreach (m[i]) {
      if (mode == 1) m[i].size() == 2;
      if (g) m[i].size() == 1;
    }
  }
endclass

// Each element's size constrained under a condition of its own
class PerElement;
  rand int m[][];
  bit sel[3] = '{1, 0, 1};
  rand bit g[3];
  int mode;
  constraint c {
    m.size() == 3;
    foreach (m[i]) {
      if (mode == 0 && i == 0) m[i].size() == 2;
      if (mode == 1 && sel[i]) m[i].size() == 2;
      if (mode == 2 && g[i]) m[i].size() == 1;
      if (mode == 3) soft m[i].size() == 2;
    }
  }
endclass

// Sizes of elements bounded only from below
class Unbounded;
  rand int m[][];
  int mode;
  constraint c {
    m.size() == 3;
    foreach (m[i]) {
      if (mode == 0) m[i].size() > 3;
      if (mode == 1) m[i].size() > 0;
      if (mode == 2) m[i].size() > 5;
    }
    foreach (m[i, j]) m[i][j] < 10;
  }
endclass

// An element's size constrained under other forms of guard
class Guards;
  rand int m[][];
  int mode;
  int other[2] = '{1, 2};
  constraint c {
    m.size() == 3;
    foreach (m[i]) {
      if (mode == 0) {
        if (i == 0) m[i].size() == 2;
        else m[i].size() == 3;
      }
      if (mode == 1) (i == 1) -> m[i].size() == 2;
      if (mode == 2) ((i == 2) ? (m[i].size() == 2) : 1'b1);
      // Read under another foreach's index: in force for every element
      if (mode == 3) foreach (other[j]) if (other[j] == i) m[i].size() == 2;
    }
  }
endclass

// The sizes of the elements of an array not randomized are state
class State;
  int s[][];
  rand int x;
  constraint c {foreach (s[i]) s[i].size() == x;}
endclass

class Modes;
  rand bit [6:0] m[][];
  constraint cm {foreach (m[i]) m[i].size() == 3;}
  function new();
    m = new[2];
  endfunction
endclass

class Unsat;
  rand bit [6:0] m[][];
  rand bit [6:0] x;
  int hard;
  constraint c {
    m.size() == 2;
    x < 8;
    foreach (m[i]) {
      m[i].size() == 2;
      foreach (m[i][j]) if (hard != 0) m[i][j] > 7'd127;
    }
  }
endclass

// Sizes of elements of arrays selected by the index of a foreach over another array
class Siblings;
  rand int unsigned a[];
  rand bit [6:0] b[][];
  rand bit [6:0] c[][];
  rand int unsigned n[];
  rand bit [6:0] s[][];
  int st[] = '{2, 0, 1};
  constraint c_sizes {
    a.size() == 3;
    b.size() == 3;
    c.size() == 3;
    n.size() == 3;
    foreach (a[i]) {
      b[i].size() == 4;
      n[i] inside {[1 : 5]};
      c[i].size() == n[i];
    }
  }
  // Over a state array
  constraint c_state {
    s.size() == 3;
    foreach (st[i]) s[i].size() == st[i];
  }
endclass

// A sibling longer than the array iterated, its other elements keeping their sizes
class SiblingLengths;
  rand int unsigned a[];
  rand bit [6:0] lo[][];
  constraint c {
    a.size() == 2;
    lo.size() == 3;
    foreach (a[i]) lo[i].size() == 4;
  }
endclass

// Element sizes in a foreach over a sibling, its rows' elements read in a with-clause
class SiblingWith;
  rand bit [2:0] a[][];
  rand bit [2:0] b[][];
  constraint c {
    a.size() == 3;
    b.size() == 3;
    foreach (b[i]) {
      a[i].size() == 2;
      b[i].size() == 2;
    }
  }
endclass

// Element sizes in a foreach over a sibling, its rows' elements read in another constraint
class SiblingNested;
  rand bit [2:0] a[][];
  rand bit [2:0] b[][];
  constraint c {
    a.size() == 2;
    b.size() == 2;
    foreach (b[i]) {
      a[i].size() == 3;
      b[i].size() == 3;
    }
  }
  constraint c_elems {foreach (b[i]) foreach (b[i][j]) a[i][j] != 0;}
endclass

// A sibling longer than the array iterated, a dynamic array and a queue: its other elements keep
// their sizes
class SiblingKeep;
  int a[] = '{1, 1};
  int qa[$] = '{1, 1};
  rand bit [6:0] b[][];
  rand bit [6:0] qb[$][];
  constraint c_dyn {foreach (a[i]) b[i].size() == 3;}
  constraint c_queue {foreach (qa[i]) qb[i].size() >= 2;}
endclass

// Element sizes compared the other way round, widened, and in a foreach over structures
typedef struct {int v;} sib_elem_t;
class SiblingForms;
  sib_elem_t sx[] = '{'{v: 1}, '{v: 2}};
  rand bit [6:0] r[][];
  rand bit [6:0] e[][];
  constraint c_rhs {
    r.size() == 2;
    foreach (sx[i]) 5 <= r[i].size();
  }
  constraint c_wide {
    e.size() == 2;
    foreach (sx[i]) 64'(sx[i].v) == 64'(e[i].size());
  }
endclass

typedef int unsigned uint_row_t[];

// Sizes of elements at constant and state indices, not a foreach's
class ConstIndex;
  rand uint_row_t m[3];
  int cap = 12;
  bit big = 1;
  constraint c {
    foreach (m[f]) m[f].size() >= 10;
    m[0].size() <= cap;
    if (big) m[2].size() == 11;
    else m[2].size() == 10;
    m[1].size() <= m[0].size();
    foreach (m[f, j]) m[f][j] < 128;
  }
endclass

// Of a dynamic array: the other elements keep their sizes; past its end, an element's size is
// that of a nonexistent element, 0
class ConstIndexDyn;
  rand bit [7:0] q[][];
  bit [1:0] k = 2;  // Narrower than an index of the sizes
  int mode;
  constraint c {
    q.size() == 4;
    q[1].size() == 4;
    q[k].size() == q[1].size() + 1;
    if (mode == 1) q[5].size() == 2;
    if (mode == 2) q[5].size() == 0;
  }
endclass

module t;
  initial begin
    automatic Sizes s = new;
    automatic Elems e = new;
    int ok;
    ok = s.randomize();
    `checkd(ok, 1);
    `checkd(s.dd.size(), 2);
    foreach (s.dd[i]) `checkd(s.dd[i].size(), 3);
    ok = e.randomize();
    `checkd(ok, 1);
    `checkd(e.dd.size(), 2);
    foreach (e.dd[i]) `checkd(e.dd[i].size(), 3);
    foreach (e.dd[i, j]) if (e.dd[i][j] <= 5) `stop;
  end

  initial begin
    automatic SizeOnly o_size = new;
    automatic int ok;
    repeat (3) begin
      ok = o_size.randomize();
      `checkd(ok, 1);
      `checkd(o_size.a2d.size(), 5);
      `checkd(o_size.a2d[0].size(), 2);
      `checkd(o_size.a2d[1].size(), 5);
      `checkd(o_size.a2d[2].size(), 4);
      `checkd(o_size.a2d[3].size(), 3);
      `checkd(o_size.a2d[4].size(), 2);
    end
    begin
      automatic Cls obj = new;
      bit outer[int], inner[int];
      bit differ, at_lo, at_hi, between;
      for (int n = 0; n < 30; ++n) begin
        if (obj.randomize() != 1) `stop;
        if (obj.lo < 5 || obj.hi > 12 || obj.lo + 2 > obj.hi) `stop;
        if (obj.arr.size() < 2 || obj.arr.size() > 3) `stop;
        outer[obj.arr.size()] = 1;
        foreach (obj.arr[i]) begin
          if (obj.arr[i].size() < 1 || obj.arr[i].size() > 3) `stop;
          inner[obj.arr[i].size()] = 1;
          if (obj.arr[i].size() != obj.arr[0].size()) differ = 1;
          foreach (obj.arr[i][j]) begin
            if (obj.arr[i][j] < obj.lo || obj.arr[i][j] > obj.hi) `stop;
            if (obj.arr[i][j] == obj.lo) at_lo = 1;
            else if (obj.arr[i][j] == obj.hi) at_hi = 1;
            else between = 1;
          end
        end
      end
      // Each kind of outcome is seen: every size, rows of one call of different sizes,
      // elements at lo, at hi and between
      if (outer.size() != 2 || inner.size() != 3) `stop;
      if (!differ || !at_lo || !at_hi || !between) `stop;
    end
  end

  initial begin
    automatic Fixed f = new;
    int ok;
    bit seen[9];
    repeat (20) begin
      ok = f.randomize();
      `checkd(ok, 1);
      foreach (f.up[i]) `checkd(f.up[i].size(), i + 1);
      foreach (f.up[i, j]) `checkd(int'(f.up[i][j]), i * 10 + j);
      foreach (f.down[i]) `checkd(f.down[i].size(), 3 - i);
      foreach (f.u[i]) begin
        if (!(f.u[i].size() inside {1, 2, 8})) `stop;
        seen[f.u[i].size()] = 1;
        foreach (f.u[i][j]) for (int k = 0; k < j; ++k) if (f.u[i][k] == f.u[i][j]) `stop;
      end
    end
    // Test: each size occurs
    if (!seen[1] || !seen[2] || !seen[8]) `stop;
  end

  initial begin
    automatic Holder h = new;
    automatic HolderSub hs = new;
    int ok;
    bit seen[6];
    // Test: the elements keep their sizes while no constraint on them is in force
    repeat (10) begin
      ok = h.randomize() with {o.en == 0; p.en == 0;};
      `checkd(ok, 1);
      foreach (h.o.f[i]) `checkd(h.o.f[i].size(), 4);
      foreach (h.p.f[i]) `checkd(h.p.f[i].size(), 4);
      `checkd(h.o.d.size(), 2);
      foreach (h.o.d[i]) `checkd(h.o.d[i].size(), i + int'(h.o.x) % 3);
      foreach (h.o.d[i, j]) `checkd(h.o.d[i][j], 7'(h.o.x + j));
      foreach (h.p.d[i]) `checkd(h.p.d[i].size(), i + int'(h.p.x) % 3);
    end
    repeat (30) begin
      ok = h.randomize() with {o.en == 1; p.en == 1;};
      `checkd(ok, 1);
      foreach (h.o.f[i]) begin
        if (!(h.o.f[i].size() inside {1, 2, 5})) `stop;
        seen[h.o.f[i].size()] = 1;
        foreach (h.o.f[i][j]) for (int k = 0; k < j; ++k) if (h.o.f[i][k] == h.o.f[i][j]) `stop;
      end
      foreach (h.p.f[i]) if (!(h.p.f[i].size() inside {1, 2, 5})) `stop;
    end
    // Test: each size occurs
    if (!seen[1] || !seen[2] || !seen[5]) `stop;
    // Test: a constraint switched off in the object
    foreach (h.o.f[i]) h.o.f[i] = new[3];
    h.o.c_f.constraint_mode(0);
    ok = h.randomize() with {o.en == 1;};
    `checkd(ok, 1);
    foreach (h.o.f[i]) `checkd(h.o.f[i].size(), 3);
    h.o.c_f.constraint_mode(1);
    // Test: an object not randomized
    h.o.rand_mode(0);
    ok = h.randomize() with {p.en == 1;};
    `checkd(ok, 1);
    foreach (h.o.f[i]) `checkd(h.o.f[i].size(), 3);
    h.o.rand_mode(1);
    repeat (10) begin
      ok = hs.randomize() with {o.en == 1;};
      `checkd(ok, 1);
      `checkd(hs.y, hs.o.x);
      foreach (hs.o.f[i]) if (!(hs.o.f[i].size() inside {1, 5})) `stop;
      foreach (hs.o.d[i]) `checkd(hs.o.d[i].size(), i + int'(hs.o.x) % 3);
    end
  end

  initial begin
    automatic SizeSum c = new;
    automatic SizeMaxHolder h = new;
    int ok;
    int sum;
    int max;
    int sizes[int];
    int maxes[int];
    for (int n = 0; n < 20; n++) begin
      // Sizes from before that do not meet the constraints
      c.arr[0] = new[9];
      h.sub.arr[1] = '{1, 2, 3, 4, 5, 6, 7, 8, 9};
      ok = c.randomize();
      `checkd(ok, 1);
      sum = 0;
      foreach (c.arr[i]) begin
        `checkd(c.arr[i].size() >= 1 && c.arr[i].size() <= 5, 1);
        sum += c.arr[i].size();
      end
      `checkd(sum, 13);
      sizes[c.arr[0].size()] = 1;
      ok = h.randomize();
      `checkd(ok, 1);
      sum = 0;
      max = 0;
      foreach (h.sub.arr[i]) begin
        `checkd(h.sub.arr[i].size() >= 2 && h.sub.arr[i].size() <= 6, 1);
        sum += h.sub.arr[i].size();
        if (h.sub.arr[i].size() > max) max = h.sub.arr[i].size();
      end
      `checkd(sum, 12);
      `checkd(h.sub.x, max);
      maxes[max] = 1;
    end
    // Several sizes and maximums are drawn
    `checkd(sizes.size() > 2, 1);
    `checkd(maxes.size() > 1, 1);
  end

  initial begin
    automatic DeepTop dt = new;
    automatic SizeOverride so = new;
    int ok;
    repeat (5) begin
      ok = dt.randomize();
      `checkd(ok, 1);
      `checkd(dt.md.tx.f.size(), 2);
      foreach (dt.md.tx.f[i]) `checkd(dt.md.tx.f[i].size(), i + 2);
      ok = so.randomize();
      `checkd(ok, 1);
      `checkd(so.m.size(), 2);
      foreach (so.m[i]) `checkd(so.m[i].size(), 3);
    end
  end

  initial begin
    automatic Back bk = new;
    int ok;
    repeat (10) begin
      ok = bk.randomize();
      `checkd(ok, 1);
      `checkd(bk.q.size(), 2);
      `checkd(bk.q[1].size(), 3);
      if (!(bk.x inside {bk.q[$]})) `stop;
    end
  end

  initial begin
    automatic Deep dp = new;
    int ok;
    int total;
    repeat (10) begin
      ok = dp.randomize();
      `checkd(ok, 1);
      foreach (dp.g[i, j]) begin
        `checkd(dp.g[i][j].size(), i + j + 1);
        total = 0;
        foreach (dp.g[i][j][k]) total += int'(dp.g[i][j][k]);
        if (total > 7) `stop;
      end
    end
  end

  initial begin
    automatic Typed ty = new;
    int ok;
    ok = ty.randomize();
    `checkd(ok, 1);
    `checkd(ty.m.size(), 2);
    foreach (ty.m[i]) `checkd(ty.m[i].size(), i + 1);
    foreach (ty.m[i, j]) `checkd(int'(ty.m[i][j]), j);
  end

  initial begin
    automatic Rnd r = new;
    int ok;
    int seen[int];
    // Test: the sizes vary, and shrink as well as grow, from call to call
    repeat (40) begin
      ok = r.randomize();
      `checkd(ok, 1);
      if (r.m.size() < 1 || r.m.size() > 4) `stop;
      foreach (r.m[i]) begin
        if (r.m[i].size() < 1 || r.m[i].size() > 4) `stop;
        seen[r.m[i].size()] = 1;
      end
      foreach (r.m[i, j]) `checkd(int'(r.m[i][j]), j + 1);
    end
    `checkd(seen.num(), 4);
  end

  initial begin
    automatic PerIndex p = new;
    automatic Procedural pr = new;
    int ok;
    ok = p.randomize();
    `checkd(ok, 1);
    `checkd(p.m.size(), 4);
    foreach (p.m[i]) `checkd(p.m[i].size(), i);
    foreach (p.m[i, j]) `checkd(int'(p.m[i][j]), i * 10 + j);
    ok = pr.randomize();
    `checkd(ok, 1);
    `checkd(pr.m.size(), 3);
    foreach (pr.m[i]) `checkd(pr.m[i].size(), i + 1);
  end

  initial begin
    automatic Queues q = new;
    int ok;
    repeat (10) begin
      ok = q.randomize();
      `checkd(ok, 1);
      `checkd(q.q.size(), 3);
      foreach (q.q[i]) `checkd(q.q[i].size(), int'(q.n) + i);
      foreach (q.q[i, j]) `checkd(int'(q.q[i][j]), i + j);
    end
  end

  initial begin
    automatic Lanes l = new;
    int ok;
    repeat (5) begin
      ok = l.randomize();
      `checkd(ok, 1);
      `checkd(l.a0.size(), 2);
      `checkd(l.a1.size(), int'(l.n));
      `checkd(l.a2.size(), 3);
      foreach (l.a0[i]) `checkd(l.a0[i].size(), 3);
      foreach (l.a1[i]) `checkd(l.a1[i].size(), 3);
      foreach (l.a2[i]) `checkd(l.a2[i].size(), 2);
    end
    l.p.lanes = 5;
    l.ports = 4;
    ok = l.randomize();
    `checkd(ok, 1);
    `checkd(l.a0.size(), 4);
    foreach (l.a0[i]) `checkd(l.a0[i].size(), 5);
    foreach (l.a1[i]) `checkd(l.a1[i].size(), 5);
    foreach (l.a2[i]) `checkd(l.a2[i].size(), 4);
  end

  initial begin
    automatic Derived d = new;
    int ok;
    ok = d.randomize();
    `checkd(ok, 1);
    `checkd(d.m.size(), 2);
    foreach (d.m[i]) `checkd(d.m[i].size(), 2);
    foreach (d.m[i, j]) `checkd(d.m[i][j], d.y);
  end

  initial begin
    automatic Excluded x = new;
    int ok;
    int seen[int];
    // Test: sizes the elements cannot be solved with are not given
    repeat (20) begin
      ok = x.randomize();
      `checkd(ok, 1);
      if (x.k == 1) `stop;
      seen[int'(x.k)] = 1;
      foreach (x.m[i]) `checkd(x.m[i].size(), int'(x.k));
      foreach (x.m[i, j]) `checkd(int'(x.m[i][j]), 20 - int'(x.k) * 4);
    end
    `checkd(seen.num(), 2);
  end

  initial begin
    automatic Guarded g = new;
    int ok;
    automatic int ones = 0;
    // Test: an element keeps its size where no constraint on it is in force
    repeat (20) begin
      g.m = new[3];
      foreach (g.m[i]) g.m[i] = new[4];
      ok = g.randomize();
      `checkd(ok, 1);
      foreach (g.m[i]) `checkd(g.m[i].size(), g.g ? 1 : 4);
      if (g.g) ++ones;
    end
    if (ones == 0 || ones == 20) `stop;
    g.mode = 1;
    ok = g.randomize() with {g == 0;};
    `checkd(ok, 1);
    foreach (g.m[i]) `checkd(g.m[i].size(), 2);
  end

  initial begin
    automatic PerElement p = new;
    automatic int ones = 0;
    int ok;
    // Test: an element whose own condition is false keeps its size
    for (int mode = 0; mode < 4; ++mode) begin
      repeat (mode == 2 ? 10 : 1) begin
        p.mode = mode;
        p.m = new[3];
        foreach (p.m[i]) p.m[i] = new[5];
        ok = p.randomize();
        `checkd(ok, 1);
        foreach (p.m[i]) begin
          case (mode)
            0: `checkd(p.m[i].size(), i == 0 ? 2 : 5)
            1: `checkd(p.m[i].size(), p.sel[i] ? 2 : 5)
            2: `checkd(p.m[i].size(), p.g[i] ? 1 : 5)
            default: `checkd(p.m[i].size(), 2)
          endcase
          if (mode == 2 && p.g[i]) ++ones;
        end
      end
    end
    if (ones == 0 || ones == 30) `stop;
  end

  initial begin
    automatic Unbounded u = new;
    int ok;
    // Test: an element keeps the size it has if the constraints allow
    u.mode = 0;
    u.m = new[3];
    foreach (u.m[i]) u.m[i] = new[5];
    ok = u.randomize();
    `checkd(ok, 1);
    foreach (u.m[i]) `checkd(u.m[i].size(), 5);
    u.mode = 1;
    foreach (u.m[i]) u.m[i] = new[2];
    ok = u.randomize();
    `checkd(ok, 1);
    foreach (u.m[i]) `checkd(u.m[i].size(), 2);
    foreach (u.m[i, j]) if (u.m[i][j] >= 10) `stop;
    // Test: else its size is bounded, small
    u.mode = 2;
    u.m.delete();
    ok = u.randomize();
    `checkd(ok, 1);
    `checkd(u.m.size(), 3);
    foreach (u.m[i]) if (u.m[i].size() <= 5 || u.m[i].size() > 8) `stop;
  end

  initial begin
    automatic Guards g = new;
    automatic State st = new;
    int ok;
    for (int mode = 0; mode < 4; ++mode) begin
      g.mode = mode;
      g.m = new[3];
      foreach (g.m[i]) g.m[i] = new[5];
      ok = g.randomize();
      `checkd(ok, 1);
      case (mode)
        0: foreach (g.m[i]) `checkd(g.m[i].size(), i == 0 ? 2 : 3)
        1: foreach (g.m[i]) `checkd(g.m[i].size(), i == 1 ? 2 : 5)
        2: foreach (g.m[i]) `checkd(g.m[i].size(), i == 2 ? 2 : 5)
        default: foreach (g.m[i]) if (i != 0) `checkd(g.m[i].size(), 2)
      endcase
    end
    st.s = new[2];
    foreach (st.s[i]) st.s[i] = new[3];
    ok = st.randomize();
    `checkd(ok, 1);
    `checkd(st.x, 3);
  end

  initial begin
    automatic Modes m = new;
    int ok;
    m.m[0] = new[5];
    m.m[1] = new[1];
    // Test: an array with rand_mode off keeps the sizes of its elements
    m.m.rand_mode(0);
    ok = m.randomize();
    `checkd(ok, 0);
    `checkd(m.m[0].size(), 5);
    `checkd(m.m[1].size(), 1);
    m.m.rand_mode(1);
    m.cm.constraint_mode(0);
    ok = m.randomize();
    `checkd(ok, 1);
    `checkd(m.m[0].size(), 5);
    `checkd(m.m[1].size(), 1);
    m.cm.constraint_mode(1);
    ok = m.randomize();
    `checkd(ok, 1);
    foreach (m.m[i]) `checkd(m.m[i].size(), 3);
  end

  initial begin
    automatic Unsat u = new;
    int ok;
    // Test: a failed randomize() leaves the arrays and the variables
    u.m = new[1];
    u.m[0] = '{7'd9, 7'd9, 7'd9};
    u.x = 13;
    u.hard = 1;
    ok = u.randomize();
    `checkd(ok, 0);
    `checkd(u.m.size(), 1);
    `checkd(u.m[0].size(), 3);
    `checkd(u.m[0][2], 7'd9);
    `checkd(u.x, 7'd13);
    ok = u.randomize() with {x == 3;};
    `checkd(ok, 0);
    `checkd(u.m.size(), 1);
    `checkd(u.m[0].size(), 3);
    `checkd(u.x, 7'd13);
    u.hard = 0;
    ok = u.randomize() with {x == 3;};
    `checkd(ok, 1);
    `checkd(u.m.size(), 2);
    foreach (u.m[i]) `checkd(u.m[i].size(), 2);
    `checkd(u.x, 7'd3);
  end

  initial begin
    automatic Siblings sb = new;
    automatic SiblingLengths sl = new;
    int ok;
    // Test: the iterated array already has its size, the siblings are empty
    sb.a = new[3];
    repeat (10) begin
      ok = sb.randomize();
      `checkd(ok, 1);
      foreach (sb.a[i]) begin
        `checkd(sb.b[i].size(), 4);
        `checkd(sb.c[i].size(), int'(sb.n[i]));
      end
      foreach (sb.st[i]) `checkd(sb.s[i].size(), sb.st[i]);
      sb.b.delete();
      sb.c.delete();
    end
    sl.lo = new[3];
    sl.lo[2] = new[7];
    ok = sl.randomize();
    `checkd(ok, 1);
    `checkd(sl.lo[0].size(), 4);
    `checkd(sl.lo[1].size(), 4);
    `checkd(sl.lo[2].size(), 7);
  end

  initial begin
    automatic SiblingKeep sk = new;
    int ok;
    repeat (10) begin
      sk.b = new[3];
      foreach (sk.b[k]) sk.b[k] = new[7];
      sk.qb.delete();
      for (int k = 0; k < 3; ++k) begin
        bit [6:0] row[];
        row = new[k * 2 + 1];
        sk.qb.push_back(row);
      end
      ok = sk.randomize();
      `checkd(ok, 1);
      `checkd(sk.b[0].size(), 3);
      `checkd(sk.b[1].size(), 3);
      `checkd(sk.b[2].size(), 7);
      `checkd(sk.qb.size(), 3);
      if (sk.qb[0].size() < 2 || sk.qb[1].size() < 2) `stop;
      `checkd(sk.qb[2].size(), 5);
    end
  end

  initial begin
    automatic SiblingForms sf = new;
    int ok;
    repeat (5) begin
      ok = sf.randomize();
      `checkd(ok, 1);
      if (sf.r[0].size() < 5 || sf.r[1].size() < 5) `stop;
      `checkd(sf.e[0].size(), 1);
      `checkd(sf.e[1].size(), 2);
    end
  end

  initial begin
    automatic ConstIndex ci = new;
    automatic ConstIndexDyn cd = new;
    int ok;
    repeat (5) begin
      ok = ci.randomize();
      `checkd(ok, 1);
      foreach (ci.m[f]) if (ci.m[f].size() < 10) `stop;
      if (ci.m[0].size() > 12) `stop;
      `checkd(ci.m[2].size(), 11);
      if (ci.m[1].size() > ci.m[0].size()) `stop;
    end
    cd.q = new[4];
    cd.q[0] = new[7];
    cd.q[3] = new[2];
    ok = cd.randomize();
    `checkd(ok, 1);
    `checkd(cd.q[0].size(), 7);
    `checkd(cd.q[1].size(), 4);
    `checkd(cd.q[2].size(), 5);
    `checkd(cd.q[3].size(), 2);
    cd.mode = 1;
    ok = cd.randomize();
    `checkd(ok, 0);
    cd.mode = 2;
    ok = cd.randomize();
    `checkd(ok, 1);
  end

  initial begin
    automatic SiblingNested sn = new;
    int ok;
    repeat (5) begin
      ok = sn.randomize();
      `checkd(ok, 1);
      foreach (sn.a[i]) `checkd(sn.a[i].size(), 3);
      foreach (sn.a[i, j]) if (sn.a[i][j] == 0) `stop;
    end
  end

  initial begin
    automatic SiblingWith sw = new;
    int ok;
    repeat (5) begin
      ok = sw.randomize() with {foreach (b[i, j]) a[i][j] != 0;};
      `checkd(ok, 1);
      foreach (sw.a[i]) `checkd(sw.a[i].size(), 2);
      foreach (sw.a[i, j]) if (sw.a[i][j] == 0) `stop;
    end
  end

  initial begin
    #1;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
