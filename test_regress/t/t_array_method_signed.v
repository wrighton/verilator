// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkq1(gotq,expv) do if (gotq.size() !== 1 || gotq[0] !== (expv)) begin $write("%%Error: %s:%0d:  got size=%0d [0]='h%x exp='h%x\n", `__FILE__,`__LINE__, gotq.size(), gotq[0], (expv)); `stop; end while(0);
`define checkr(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got=%f exp=%f\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Cls;
  int v;
endclass

class Ord #(
    int W = 8
);
  typedef bit signed [W-1:0] T;
  localparam T MINV = {1'b1, {(W - 1) {1'b0}}};
  localparam T MAXV = ~MINV;
  static task check();
    // Test: ordering methods order signed elements of W bits by value
    T q[$];
    T d[];
    T f[4];
    T a[int];
    T v[$];
    q = '{T'(3), MINV, MAXV, T'(-1)};
    d = '{T'(3), MINV, MAXV, T'(-1)};
    f = '{T'(3), MINV, MAXV, T'(-1)};
    a = '{0: T'(3), 1: MINV, 2: MAXV, 3: T'(-1)};
    v = q.min;
    `checkq1(v, MINV);
    v = q.max;
    `checkq1(v, MAXV);
    v = d.min;
    `checkq1(v, MINV);
    v = d.max;
    `checkq1(v, MAXV);
    v = f.min;
    `checkq1(v, MINV);
    v = f.max;
    `checkq1(v, MAXV);
    v = a.min;
    `checkq1(v, MINV);
    v = a.max;
    `checkq1(v, MAXV);
    // Test: the extreme as the second of a pair, or as a last odd element, after the first
    q = '{T'(3), T'(1), MINV};
    v = q.min;
    `checkq1(v, MINV);
    q = '{T'(3), T'(1), MAXV};
    v = q.max;
    `checkq1(v, MAXV);
    q = '{T'(3), T'(1), T'(2), MINV};
    v = q.min;
    `checkq1(v, MINV);
    q = '{T'(3), T'(1), T'(2), MAXV};
    v = q.max;
    `checkq1(v, MAXV);
    q = '{T'(3), MINV, MAXV, T'(-1)};
    q.sort;
    `checkh(q[0], MINV);
    `checkh(q[1], T'(-1));
    `checkh(q[2], T'(3));
    `checkh(q[3], MAXV);
    d.rsort;
    `checkh(d[0], MAXV);
    `checkh(d[1], T'(3));
    `checkh(d[2], T'(-1));
    `checkh(d[3], MINV);
    f.sort;
    `checkh(f[0], MINV);
    `checkh(f[1], T'(-1));
    `checkh(f[2], T'(3));
    `checkh(f[3], MAXV);
  endtask
endclass

class Rnd;
  rand int a;
endclass

class WideKey #(
    type T = bit signed [64:0],
    bit S = 1
);
  // A value ordering below 2 and one above it, both of bits above 64
  localparam T LO = S ? -(T'(1) <<< ($bits(T) - 2)) : T'(1);
  localparam T HI = T'(1) <<< ($bits(T) - 2);
  static task check();
    // Test: a 'with' key of a wide element or index, in a conditional, nested or not
    int a[T];
    int b[int];
    int r[$];
    T q[$];
    T n[$];
    T v[$];
    a[LO] = 31;
    a[HI] = 42;
    b[7] = 1;
    b[11] = 2;
    q = '{HI, T'(3)};
    n = '{HI, LO};
    r = a.min(x) with (b.min(y) with (y.index == 7 ? x.index : T'(2)) [0]);
    `checkq1(r, 31);
    r = a.max(x) with (b.min(y) with (y.index == 7 ? x.index : T'(2)) [0]);
    `checkq1(r, 42);
    r = a.min() with (item == 31 ? item.index : T'(2));
    `checkq1(r, 31);
    r = a.max() with (item == 31 ? item.index : T'(2));
    `checkq1(r, 42);
    // The inner min picks b's 1 only where x orders below 2
    v = n.max(x) with (b.min(y) with (y == 1 ? x : T'(2)) [0]);
    `checkq1(v, HI);
    v = n.min(x) with (b.min(y) with (y == 1 ? x : T'(2)) [0]);
    `checkq1(v, LO);
    v = q.max() with (item == T'(3) ? T'(0) : item);
    `checkq1(v, HI);
    v = q.min() with (item == T'(3) ? T'(0) : item);
    `checkq1(v, T'(3));
  endtask
endclass

module t;
  typedef bit signed [4:0] s5_t;
  typedef bit signed [69:0] s70_t;
  typedef enum int {
    EN = -2,
    EZ = 0,
    EP = 1
  } e_t;

  // Test: a 'randomize() with' object named as an earlier iterator is the object
  function automatic void randomizeNamedAsIterator();
    int q[$];
    int qv[$];
    Rnd x;
    x = new;
    qv = q.max(x) with (x);
    void'(x.randomize() with {x.a == 7;});
  endfunction

  initial begin
    begin
      // Test: ordering methods of a queue order signed elements by value
      int q[$];
      int qv[$];
      q = '{5, -7, 3, -1};
      q.sort;
      `checkh(q.size(), 4);
      `checkh(q[0], -7);
      `checkh(q[1], -1);
      `checkh(q[2], 3);
      `checkh(q[3], 5);
      q.rsort;
      `checkh(q[0], 5);
      `checkh(q[1], 3);
      `checkh(q[2], -1);
      `checkh(q[3], -7);
      qv = q.min;
      `checkq1(qv, -7);
      qv = q.max;
      `checkq1(qv, 5);
      // Test: a signed 'with' key orders by value
      q.sort with (item);
      `checkh(q[0], -7);
      `checkh(q[1], -1);
      `checkh(q[2], 3);
      `checkh(q[3], 5);
      q.rsort(x) with (x);
      `checkh(q[0], 5);
      `checkh(q[1], 3);
      `checkh(q[2], -1);
      `checkh(q[3], -7);
      q.sort with (-item);
      `checkh(q[0], 5);
      `checkh(q[1], 3);
      `checkh(q[2], -1);
      `checkh(q[3], -7);
      qv = q.min with (item + 1);
      `checkq1(qv, -7);
      qv = q.max with (-item);
      `checkq1(qv, -7);
      // Test: a real 'with' key orders by value
      q.sort with (real'(item) / 2);
      `checkh(q[0], -7);
      `checkh(q[1], -1);
      `checkh(q[3], 5);
      // Test: an unsigned 'with' key of signed elements orders unsigned
      q.sort with (unsigned'(item));
      `checkh(q[0], 3);
      `checkh(q[1], 5);
      `checkh(q[2], -7);
      `checkh(q[3], -1);
      // Test: a nested 'with' clause can use the outer iterator
      q = '{1, 2, 3};
      qv = '{-1, 2};
      q.sort(x) with (x * qv.max(y) with (-x * y) [0]);
      `checkh(q[0], 3);
      `checkh(q[1], 2);
      `checkh(q[2], 1);
    end
    begin
      // Test: an outer unsigned iterator is unsigned in a nested 'with' clause
      int unsigned a[$];
      int unsigned r[$];
      int b[$];
      a = '{32'd1, 32'h8000_0000};
      b = '{1, 2};
      r = a.max(x) with (b.min(y) with (y == 1 ? x : 32'sd2) [0]);
      `checkq1(r, 32'h8000_0000);
    end
    begin
      // Test: the index of an outer unsigned iterator is unsigned in a nested 'with' clause
      int a[int unsigned];
      int r[$];
      int b[$];
      a = '{1: 5, 32'h8000_0000: 6};
      b = '{1, 2};
      r = a.max(x) with (b.min(y) with (y == 1 ? x.index : 32'sd2) [0]);
      `checkq1(r, 6);
    end
    begin
      // Test: an outer iterator is of its type after an inner clause of the same name
      int unsigned a[$];
      int unsigned r[$];
      int b[$];
      a = '{32'd1, 32'h8000_0000};
      b = '{1, 2};
      r = a.max(x) with (b.min(x) with (x) [0] * 0 + b.min(y) with (y == 1 ? x : 32'sd2) [0]);
      `checkq1(r, 32'h8000_0000);
    end
    begin
      // Test: an inner iterator of the same name as the outer one is of its own type
      int q[$];
      int unsigned u[$];
      q = '{2, 3, 1};
      u = '{32'hffff_ffff, 1};
      q.sort with (item * u.min with (item) [0]);
      `checkh(q[0], 1);
      `checkh(q[1], 2);
      `checkh(q[2], 3);
    end
    begin
      // Test: dynamic and fixed-size arrays, narrow and wide elements
      byte d[];
      byte dv[$];
      s5_t u[4];
      s5_t uv[$];
      int h[3:1];
      int hv[$];
      shortint n[1:3];
      shortint nv[$];
      longint l[3];
      longint lv[$];
      s70_t w[$];
      s70_t wv[$];
      e_t e[$];
      int bq[$:3];
      int bqv[$];
      d = '{8'sd100, -8'sd100, 8'sd0};
      d.sort;
      `checkh(d[0], -8'sd100);
      `checkh(d[1], 8'sd0);
      `checkh(d[2], 8'sd100);
      dv = d.max;
      `checkq1(dv, 8'sd100);
      u = '{5'sd3, -5'sd16, 5'sd15, -5'sd1};
      u.sort;
      `checkh(u[0], -5'sd16);
      `checkh(u[1], -5'sd1);
      `checkh(u[2], 5'sd3);
      `checkh(u[3], 5'sd15);
      u.rsort;
      `checkh(u[0], 5'sd15);
      `checkh(u[1], 5'sd3);
      `checkh(u[2], -5'sd1);
      `checkh(u[3], -5'sd16);
      uv = u.min;
      `checkq1(uv, -5'sd16);
      h = '{-3, 11, -29};
      hv = h.min;
      `checkq1(hv, -29);
      hv = h.max;
      `checkq1(hv, 11);
      n = '{16'sd300, -16'sd300, -16'sd2};
      nv = n.max;
      `checkq1(nv, 16'sd300);
      n.rsort;
      `checkh(n[1], 16'sd300);
      `checkh(n[2], -16'sd2);
      `checkh(n[3], -16'sd300);
      l = '{64'sd1 <<< 40, -64'sd1 <<< 40, 64'sd7};
      lv = l.min;
      `checkq1(lv, -64'sd1 <<< 40);
      lv = l.max with (item);
      `checkq1(lv, 64'sd1 <<< 40);
      w = '{70'sd5, -70'sd5, 70'sd1 <<< 68};
      w.sort;
      `checkh(w[0], -70'sd5);
      `checkh(w[1], 70'sd5);
      `checkh(w[2], 70'sd1 <<< 68);
      wv = w.min;
      `checkq1(wv, -70'sd5);
      // Test: a bounded queue
      bqv = bq.min;
      `checkh(bqv.size(), 0);
      bq = '{4, -6, 2};
      bqv = bq.min;
      `checkq1(bqv, -6);
      bqv = bq.max;
      `checkq1(bqv, 4);
      bq.sort;
      `checkh(bq[0], -6);
      `checkh(bq[1], 2);
      `checkh(bq[2], 4);
      e = '{EP, EN, EZ};
      e.sort;
      `checkh(e[0] === EN, 1'b1);
      `checkh(e[1] === EZ, 1'b1);
      `checkh(e[2] === EP, 1'b1);
    end
    begin
      // Test: real elements order by value
      real r[3];
      real rv[$];
      r = '{0.75, -0.5, 0.25};
      rv = r.min;
      `checkr(rv[0], -0.5);
      rv = r.min with (item);
      `checkr(rv[0], -0.5);
      rv = r.max with (item);
      `checkr(rv[0], 0.75);
    end
    begin
      // Test: a 'with' clause of real, string and class elements gets each as of its type
      real r[3];
      real rv[$];
      string s[3];
      string sv[$];
      Cls c[3];
      Cls cv[$];
      int m[2][2];
      int mv[$][2];
      bit [63:0] u64f[2];
      bit [63:0] u64v[$];
      bit [32:0] u33f[2];
      bit [32:0] u33v[$];
      r = '{0.75, -0.5, 0.25};
      rv = r.min with (item + 0.0);
      `checkr(rv[0], -0.5);
      rv = r.max with (item * 2.0);
      `checkr(rv[0], 0.75);
      s = '{"b", "a", "c"};
      sv = s.min with (item.toupper());
      `checkh(sv[0] == "a", 1'b1);
      sv = s.max with (item.toupper());
      `checkh(sv[0] == "c", 1'b1);
      foreach (c[i]) begin
        c[i] = new;
        c[i].v = 3 - 2 * i;
      end
      cv = c.min with (item.v);
      `checkh(cv[0].v, -1);
      cv = c.max with (item.v);
      `checkh(cv[0].v, 3);
      // Test: a 'with' clause of elements of more than 32 bits gets each whole
      u64f = '{64'h1_0000_0000, 64'h2};
      u64v = u64f.max with (item);
      `checkh(u64v[0], 64'h1_0000_0000);
      u33f = '{33'h1_0000_0000, 33'h2};
      u33v = u33f.min with (item + 1);
      `checkh(u33v[0], 33'h2);
      // Test: unpacked array elements order by a 'with' key of an element of each
      m = '{'{5, 0}, '{-3, 9}};
      mv = m.min with (item[0]);
      `checkh(mv[0][1], 9);
    end
    begin
      // Test: associative arrays order signed values by value
      int a[string];
      int av[$];
      a = '{"x": 4, "y": -4, "z": 0};
      av = a.min;
      `checkq1(av, -4);
      av = a.max;
      `checkq1(av, 4);
      av = a.min with (-item);
      `checkq1(av, 4);
    end
    begin
      // Test: item.index of an associative array is its key
      typedef enum byte {
        KN = -3,
        KP = 2
      } k_t;
      int ai[int];
      longint al[longint];
      byte ab[byte];
      int ae[k_t];
      int iv[$];
      longint lv[$];
      byte bv[$];
      ai = '{-5: 2, 3: 1};
      iv = ai.min with (item.index);
      `checkq1(iv, 2);
      iv = ai.max with (item.index);
      `checkq1(iv, 1);
      al = '{-64'sd1 <<< 40: 64'd7, 64'sd9: 64'd8};
      lv = al.min with (item.index);
      `checkq1(lv, 64'd7);
      ab = '{-8'sd7: 8'd1, 8'sd7: 8'd2};
      bv = ab.max with (item.index);
      `checkq1(bv, 8'd2);
      ae = '{KN: 10, KP: 20};
      iv = ae.min with (item.index);
      `checkq1(iv, 10);
    end
    WideKey#(bit signed [64:0], 1)::check();
    WideKey#(bit [64:0], 0)::check();
    WideKey#(bit signed [128:0], 1)::check();
    WideKey#(bit [128:0], 0)::check();
    Ord#(15)::check();
    Ord#(31)::check();
    Ord#(33)::check();
    Ord#(63)::check();
    Ord#(64)::check();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
