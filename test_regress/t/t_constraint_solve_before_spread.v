// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A variable solved before another takes each value it may about as often, whatever the
// solver's own choice of model: its layer is spread as the final layer is

`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);

class Few;
  rand bit [31:0] n;
  rand bit [7:0] t;
  constraint c_n {
    n inside {[0 : 3]};
    t == 8'(n);
  }
  constraint c_order {solve n before t;}
endclass

// A range that is not a power of two: its ties that conflict are split down to bits, which
// would leave the values over 3 to the solver, but n's range constraint gives its first tie
class Six;
  rand bit [31:0] n;
  rand bit [7:0] t;
  constraint c_n {
    n inside {[0 : 5]};
    t == 8'(n);
  }
  constraint c_order {solve n before t;}
endclass

// A layer of more terms keeps one random parity over its bits, and a queue's size, which
// costs one check
class Many;
  rand bit [7:0] a[16];
  rand bit [7:0] q[$];
  rand bit [7:0] s;
  constraint c_a {
    foreach (a[i]) a[i] < 8'd200;
    q.size() inside {[1 : 3]};
    foreach (q[i]) q[i] != 0;
    s == a[0] + q[0];
  }
  constraint c_order {solve a, q before s;}
endclass

// A layer of 9 to 16 terms: with fixed bits, of two ranges, and of a few values far apart
class Mixed;
  rand bit [11:0] a;
  rand bit [6:0] b[2][3];
  rand int c;
  rand shortint d;
  rand byte e[5];
  rand int sum;
  rand bit [6:0] x;
  constraint c_a {a[4:1] == 4'b1001;}
  constraint c_b {foreach (b[i, j]) b[i][j][2:0] == 3'(j + 1);}
  constraint c_c {c inside {[-1000 : -1], [200000 : 202999]};}
  constraint c_d {d inside {-31000, -7, 12, 900, 29999};}
  constraint c_e {foreach (e[i]) e[i] inside {-100, 3, 121};}
  constraint c_sum {
    sum == int'(a) - c + int'(d) + int'(e[2]);
    x == (b[0][1] ^ b[1][2]);
  }
  constraint c_order {
    solve d, c, e before sum;
    solve a, b before sum, x;
  }
endclass

// A variable with rand_mode off keeps its value, so it is not a term of its layer: the layer
// of n and an array of 8 such elements is spread as one of n alone
class Frozen;
  rand bit [31:0] n;
  rand bit [7:0] a[8];
  rand bit [7:0] t;
  constraint c_n {
    n inside {[0 : 3]};
    t == a[0] + 8'(n);
  }
  constraint c_order {solve a, n before t;}
endclass

// A size solved apart from the elements, after a variable ordered before it: the variable still
// takes each value about as often
class SizeAfter;
  rand bit mode;
  rand int unsigned len;
  rand bit [2:0] q[];
  constraint c_q {
    q.size() == len;
    len inside {[1 : 8]};
    foreach (q[i]) q[i] != 0;
  }
  constraint c_mode {
    mode == 0 -> len == 1;
    solve mode before len;
  }
endclass

// Likewise for a variable of a dist
class SizeAfterDist;
  rand bit mode;
  rand int unsigned len;
  rand bit [2:0] q[];
  constraint c_q {
    q.size() == len;
    len inside {[1 : 8]};
    foreach (q[i]) q[i] != 0;
  }
  constraint c_mode {
    mode dist {
      0 := 1,
      1 := 3
    };
    mode == 0 -> len == 1;
    solve mode before len;
  }
endclass

// A variable ordered before one an array's size equals: the size takes the range of what it
// equals, so each value of that variable is about as often taken
class SizeEquals;
  rand bit mode;
  rand int unsigned len;
  rand int q[];
  constraint c_q {
    q.size() == len;
    len inside {[1 : 8]};
  }
  constraint c_mode {
    mode == 0 -> len == 1;
    solve mode before len;
  }
endclass

// A variable equal to one of the other signedness, both ranged, the signed range crossing zero:
// each value of both ranges is taken
class SignedEquals;
  rand bit signed [7:0] xs;
  rand bit [7:0] yu;
  rand bit [7:0] z;
  constraint c_r {
    xs inside {[-3 : 3]};
    yu inside {[0 : 2], [250 : 255]};
  }
  constraint c_a {yu == xs;}
  constraint c_o {
    solve yu before z;
    z != yu;
  }
endclass

// An order of a select out of range, which the solve drops, leaves the values as without it
class DroppedPlain;
  rand bit [3:0] a;
  rand bit [3:0] b;
  rand bit [3:0] y;
  rand bit [3:0] w;
  constraint c_r {
    a == b;
    a inside {[2 : 9]};
    b inside {[5 : 12]};
    soft y == 7;
  }
endclass

class DroppedOrder extends DroppedPlain;
  rand bit [2:0] x;
  int idx = 7;
  constraint c_o {solve x[idx] before w;}
endclass

// A randc variable equal to an ordered one keeps its cycle
class RandcEquals;
  rand bit [3:0] a;
  randc bit [3:0] r;
  rand bit [3:0] z;
  constraint c_eq {
    a == r;
    z != a;
    solve a before z;
  }
endclass

// An equality in either branch of a state condition holds in that branch only
class StateEquals;
  bit sel;
  rand bit [3:0] a;
  rand bit [3:0] b;
  rand bit [3:0] c;
  rand bit [3:0] z;
  constraint c_eq {
    if (sel) {a == b;} else {a == c;}
    b inside {[1 : 3]};
    c inside {[8 : 10]};
    z != a;
    solve a before z;
  }
endclass

// A class extending an ordered class shares its order, so an equality of its own takes the
// range of the variable it is equal to
class OrderedBase;
  rand bit m;
  rand bit [7:0] x;
  constraint c_order {
    m -> x < 8'd3;
    solve m before x;
  }
endclass

class EqualsDerived extends OrderedBase;
  rand bit [7:0] y;
  constraint c_eq {
    y == x;
    y inside {[1 : 4]};
  }
endclass

// An ordered variable equal to one only it is ranged by takes that range
class RangedFirst;
  rand bit [7:0] y;
  rand bit [7:0] x;
  rand bit [7:0] z;
  constraint c_eq {
    y inside {[3 : 6]};
    y == x;
    z != x;
    solve x before z;
  }
endclass

module t;
  // Of the values of mode and len, and those of len with mode 1
  task automatic check_size_after(bit with_call);
    automatic SizeAfter a = new;
    automatic int modes[2] = '{0, 0};
    automatic int lens[9] = '{0, 0, 0, 0, 0, 0, 0, 0, 0};
    automatic int ok;
    a.srandom(1);
    repeat (400) begin
      ok = with_call ? a.randomize() with {len > 0;} : a.randomize();
      `checkd(ok, 1);
      `checkd(a.q.size(), a.len);
      modes[a.mode]++;
      if (a.mode) lens[a.len]++;
    end
    // 200 each expected
    foreach (modes[i]) `check_range(modes[i], 150, 250);
    // 25 each expected
    for (int i = 1; i <= 8; ++i) `check_range(lens[i], 8, 50);
  endtask

  task automatic check_mixed();
    int ok;
    Mixed m = new;
    int ds[shortint];
    int es[byte];
    int a_bits[12];
    int b_bits[7];
    int c_neg = 0;
    int same = 0;
    bit [11:0] last_a = 0;
    m.srandom(7);
    for (int n = 0; n < 440; ++n) begin
      if (n % 11 == 10) begin
        // Few solutions, which must not change those of the next calls
        ok = m.randomize() with {
          d == 900;
          c > 202997;
          foreach (e[i]) e[i] == -8'sd100;
          a < 12'd64;
        };
        `checkd(ok, 1);
        `checkd(m.d, 900);
        `check_range(m.c, 202998, 202999);
        `check_range(m.a, 18, 51);
        foreach (m.e[i]) `checkd(int'(m.e[i]), -100);
      end
      else begin
        ok = m.randomize();
        `checkd(ok, 1);
        ++ds[m.d];
        foreach (m.e[i]) ++es[m.e[i]];
        foreach (a_bits[i]) a_bits[i] += int'(m.a[i]);
        foreach (b_bits[i]) b_bits[i] += int'(m.b[1][0][i]);
        if (m.c < 0) ++c_neg;
        if (m.a == last_a) ++same;
      end
      last_a = m.a;
      `checkd(m.a[4:1], 4'b1001);
      foreach (m.b[i, j]) `checkd(int'(m.b[i][j]) % 8, j + 1);
      if (!(m.c inside {[-1000 : -1], [200000 : 202999]})) `stop;
      `checkd(m.sum, int'(m.a) - m.c + int'(m.d) + int'(m.e[2]));
      `checkd(m.x, m.b[0][1] ^ m.b[1][2]);
    end
    // Expected are 80 of 400 with standard deviation 8, 667 of 2000 with 21, 200 of 400 with
    // 10, 100 of 400 with 9, and 2 of 400
    `checkd(ds.num(), 5);
    foreach (ds[v]) `check_range(ds[v], 35, 130);
    `checkd(es.num(), 3);
    foreach (es[v]) `check_range(es[v], 535, 800);
    foreach (a_bits[i]) if (i == 0 || i > 4) `check_range(a_bits[i], 140, 260);
    foreach (b_bits[i]) if (i > 2) `check_range(b_bits[i], 140, 260);
    `check_range(c_neg, 45, 160);
    `check_range(same, 0, 15);
  endtask

  initial begin
    automatic Few f = new;
    automatic Many m = new;
    automatic Frozen z = new;
    automatic Six x = new;
    automatic int xs[6] = '{0, 0, 0, 0, 0, 0};
    automatic int zs[4] = '{0, 0, 0, 0};
    automatic int seen[4] = '{0, 0, 0, 0};
    automatic int ok;
    f.srandom(1);
    repeat (200) begin
      ok = f.randomize();
      `checkd(ok, 1);
      `checkd(int'(f.t), int'(f.n));
      seen[f.n]++;
    end
    // 50 each expected
    foreach (seen[i]) `check_range(seen[i], 25, 80);
    foreach (z.a[i]) z.a[i] = 8'(i);
    z.a.rand_mode(0);
    z.srandom(1);
    repeat (200) begin
      ok = z.randomize();
      `checkd(ok, 1);
      `checkd(z.a[3], 8'd3);
      `checkd(z.t, z.a[0] + 8'(z.n));
      zs[z.n]++;
    end
    foreach (zs[i]) `check_range(zs[i], 25, 80);
    x.srandom(1);
    repeat (300) begin
      ok = x.randomize();
      `checkd(ok, 1);
      `checkd(int'(x.t), int'(x.n));
      xs[x.n]++;
    end
    // 50 each expected
    foreach (xs[i]) `check_range(xs[i], 25, 75);
    repeat (10) begin
      ok = m.randomize();
      `checkd(ok, 1);
      foreach (m.a[i]) `checkd(m.a[i] < 8'd200, 1'b1);
      `checkd(m.q.size() >= 1 && m.q.size() <= 3, 1'b1);
      foreach (m.q[i]) `checkd(m.q[i] != 0, 1'b1);
      `checkd(m.s, m.a[0] + m.q[0]);
    end
    check_mixed();
    check_size_after(0);
    check_size_after(1);
    begin
      automatic SizeAfterDist d = new;
      automatic int dist_modes[2] = '{0, 0};
      d.srandom(1);
      repeat (400) begin
        ok = d.randomize();
        `checkd(ok, 1);
        `checkd(d.q.size(), d.len);
        dist_modes[d.mode]++;
      end
      // 100 and 300 expected
      `check_range(dist_modes[0], 60, 140);
    end
    begin
      automatic SizeEquals e = new;
      automatic int equal_lens[9] = '{0, 0, 0, 0, 0, 0, 0, 0, 0};
      e.srandom(1);
      repeat (1600) begin
        ok = e.randomize();
        `checkd(ok, 1);
        `checkd(e.q.size(), e.len);
        if (e.mode) equal_lens[e.len]++;
      end
      // 100 each expected, standard deviation about 10
      for (int i = 1; i <= 8; ++i) `check_range(equal_lens[i], 60, 145);
    end
    begin
      automatic SignedEquals g = new;
      automatic int high = 0;
      g.srandom(1);
      repeat (600) begin
        ok = g.randomize();
        `checkd(ok, 1);
        `checkd(g.yu, $unsigned(g.xs));
        high += int'(g.yu >= 8'd250);
      end
      // 300 expected, of 253, 254 and 255
      `check_range(high, 230, 370);
    end
    begin
      automatic DroppedOrder dropped = new;
      automatic DroppedOrder unordered = new;
      unordered.c_o.constraint_mode(0);
      dropped.srandom(1);
      unordered.srandom(1);
      repeat (200) begin
        ok = dropped.randomize();
        `checkd(ok, 1);
        ok = unordered.randomize();
        `checkd(ok, 1);
        `checkd(dropped.a, unordered.a);
        `checkd(dropped.b, unordered.b);
        `checkd(dropped.y, unordered.y);
        `checkd(dropped.w, unordered.w);
        `checkd(dropped.x, unordered.x);
      end
    end
    begin
      automatic RandcEquals q = new;
      automatic bit [15:0] seen = '0;
      q.srandom(1);
      repeat (16) begin
        ok = q.randomize();
        `checkd(ok, 1);
        `checkd(q.a, q.r);
        `checkd(q.z != q.a, 1'b1);
        seen[q.r] = 1'b1;
      end
      // A cycle takes every value once
      `checkd(seen, 16'hffff);
    end
    begin
      automatic StateEquals s = new;
      s.srandom(1);
      repeat (100) begin
        s.sel = 1'b1;
        ok = s.randomize();
        `checkd(ok, 1);
        `checkd(s.a, s.b);
        `check_range(s.a, 1, 3);
        s.sel = 1'b0;
        ok = s.randomize();
        `checkd(ok, 1);
        `checkd(s.a, s.c);
        `check_range(s.a, 8, 10);
      end
    end
    begin
      automatic EqualsDerived e = new;
      automatic int ms = 0;
      e.srandom(1);
      repeat (400) begin
        ok = e.randomize();
        `checkd(ok, 1);
        `checkd(e.y, e.x);
        `check_range(e.y, 1, 4);
        if (e.m) `check_range(e.y, 1, 2);
        ms += int'(e.m);
      end
      // The order takes m as often either way: 200 expected, standard deviation 10
      `check_range(ms, 150, 250);
    end
    begin
      automatic RangedFirst r = new;
      automatic int xs[8] = '{0, 0, 0, 0, 0, 0, 0, 0};
      r.srandom(1);
      repeat (400) begin
        ok = r.randomize();
        `checkd(ok, 1);
        `checkd(r.x, r.y);
        `check_range(r.x, 3, 6);
        `checkd(r.z != r.x, 1'b1);
        ++xs[3'(r.x)];
      end
      // 100 each expected, standard deviation about 9
      for (int i = 3; i <= 6; ++i) `check_range(xs[i], 60, 145);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
