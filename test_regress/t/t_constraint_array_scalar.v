// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Random arrays that the constraints read only by element, each at an index known
// before the solve, are given to the solver element by element

// Table lookups by a random index into a state array, under a foreach
class Table;
  bit [15:0] tbl[];
  rand bit [7:0] idx[];
  rand bit [15:0] y[];
  rand bit [7:0] free;  // Unconstrained: randomized after the solve, which keeps its values
  int n;
  constraint c {
    idx.size() == n;
    y.size() == n;
    foreach (idx[k]) {
      32'(idx[k]) < n;
      y[k] == tbl[idx[k]];
    }
  }
endclass

// A fixed array, and an element of a size-solved array the array has no element at yet
class Mixed;
  rand bit [6:0] fixed_a[4];
  rand bit [7:0] grow[];
  rand bit [3:0] w;
  rand bit [3:0] w2;
  constraint c {
    fixed_a[0] == 7'd5;
    fixed_a[3] > fixed_a[0];
    grow.size() inside {[1 : 10]};
    grow[5] == 8'd7;
    w < 4'd8;
    w2 > w;
  }
  // A phased solve, whose phase values name the elements too
  constraint c_order {solve w before w2;}
  // Constraints no solution satisfies, reported with the arrays declared by element
  function int contradict();
    return randomize() with {
      w == 4'd1;
      w == 4'd2;
    };
  endfunction
endclass

// The inner object's own constraints, merged into the holder's solve
class Inner;
  rand bit [7:0] arr[4];
  rand bit [7:0] k;
  constraint c {
    arr[3] == 8'd33;
    arr[1] == arr[0] + 8'd1;
  }
endclass
// A derived class declaring constraints has a held object merge them itself
class InnerDerived extends Inner;
  constraint d {arr[2] == 8'd44;}
endclass
class Holder;
  rand Inner h;
  rand bit [7:0] v;
  // A constraint on a member of h merges h's own constraints into this solve, where its
  // arrays are declared element by element under h
  constraint c {
    v == 8'd9;
    h.k == v + 8'd1;
  }
  function new;
    InnerDerived d;
    d = new;
    h = d;
  endfunction
endclass

// Elements wider than 64 bits
class Wide;
  rand bit [1023:0] big[3];
  constraint c {
    big[0] > (1024'h1 << 1020);
    big[1] < 1024'd10;
    big[2] == big[1] + 1024'd1;
  }
endclass

// Elements of odd widths above 64 bits, also signed, across a word boundary
class WideOdd;
  rand bit [99:0] a[4];
  rand bit [64:0] b[2];
  rand bit signed [129:0] s[3];
  constraint c {
    a[0] > (100'h1 << 96);
    a[1] == a[0] + 100'd1;
    a[2] < 100'd1000;
    a[3] == ~a[2];
    b[0] == {1'b1, 64'h0};
    b[1] == b[0] - 65'd1;
    s[0] < 0;
    s[1] == s[0] - 130'sd5;
    s[2] > 0;
  }
endclass

// Reductions of arrays, with and without 'with', each of their elements
class Reduce;
  rand bit [7:0] rs[4];
  rand bit [7:0] rp[3];
  rand bit [7:0] ra[3];
  rand bit [7:0] ro[3];
  rand bit [7:0] rx[3];
  constraint c {
    foreach (rs[i]) rs[i] < 8'd10;
    rs.sum() with (int'(item)) == 20;
    rs.sum() == 8'd20;
    foreach (rp[i]) rp[i] inside {[1 : 4]};
    rp.product() with (int'(item)) == 24;
    rp.product() == 8'd24;
    ra.and() == 8'h0f;
    ra.and() with (item | 8'h0f) == 8'h0f;
    ro.or() == 8'hf0;
    ro.or() with (item & 8'h30) == 8'h30;
    rx.xor() == 8'h55;
    rx.xor() with (item.index == 0 ? item : 8'h00) == 8'h11;
  }
endclass

// An array read whole keeps the arrays it is solved with whole too
class Both;
  rand bit [7:0] whole[3];
  rand bit [7:0] elems[3];
  constraint c {
    whole.sum() with (16'(item)) == 16'd30;
    unique {whole};
    elems[1] == 8'd2;
  }
endclass

// Elements at an index the solver gives: q[$] of a queue whose size is solved, and at a random
// offset from it
class Last;
  bit [15:0] tbl[];
  rand bit [7:0] idx[$];
  rand bit [15:0] y[$];
  rand bit [7:0] k;
  int n;
  constraint c {
    idx.size() == n;
    y.size() == n;
    idx[$] < n;
    idx[$] > 0;
    idx[$] != idx[$-1];
    k < 3;
    y[$-k] == 16'd10;
    foreach (idx[i]) {
      32'(idx[i]) < n;
      y[i] == tbl[idx[i]];
    }
  }
endclass

// At the index of an element selected by a known index too: only a size of two or more has a
// last element other than the first
class Ordered;
  rand byte unsigned q[$];
  constraint c {
    q.size() inside {[1 : 4]};
    q[$] > q[0];
  }
endclass

module t;
  initial begin
    Table tb;
    Mixed m;
    Holder hd;
    Last la;
    Ordered od;
    Both b;
    Reduce rd;
    Wide wd;
    WideOdd wo;
    int ok;
    bit seen[int];
    tb = new;
    tb.n = 16;
    tb.tbl = new[tb.n];
    foreach (tb.tbl[i]) tb.tbl[i] = 16'(i * 3 + 1);
    repeat (4) begin
      ok = tb.randomize();
      `checkd(ok, 1);
      `checkd(tb.idx.size(), tb.n);
      `checkd(tb.y.size(), tb.n);
      foreach (tb.idx[k]) begin
        `checkd(tb.idx[k] < tb.n, 1);
        `checkd(tb.y[k], tb.tbl[tb.idx[k]]);
        seen[tb.idx[k]] = 1;
      end
    end
    // The solution is spread over the indices: at least a quarter of them, over 4 calls
    `checkd(seen.num() >= tb.n / 4, 1);

    m = new;
    repeat (4) begin
      ok = m.randomize();
      `checkd(ok, 1);
      `checkd(m.fixed_a[0], 5);
      `checkd(m.fixed_a[3] > m.fixed_a[0], 1);
      `checkd(m.grow.size() >= 6, 1);
      `checkd(m.grow[5], 7);
      `checkd(m.w < 8, 1);
      `checkd(m.w2 > m.w, 1);
    end
    // A check alone of the current values
    ok = m.randomize(null);
    `checkd(ok, 1);
    m.fixed_a[0] = 7'd6;
    ok = m.randomize(null);
    `checkd(ok, 0);
    // Constraints no solution satisfies leave the values
    m.fixed_a[0] = 7'd5;
    ok = m.contradict();
    `checkd(ok, 0);
    `checkd(m.fixed_a[0], 5);

    hd = new;
    repeat (3) begin
      ok = hd.randomize();
      `checkd(ok, 1);
      `checkd(hd.v, 9);
      `checkd(hd.h.k, 10);
      `checkd(hd.h.arr[3], 33);
      `checkd(hd.h.arr[2], 44);
      `checkd(hd.h.arr[1], 8'(hd.h.arr[0] + 1));
    end

    wd = new;
    repeat (3) begin
      ok = wd.randomize();
      `checkd(ok, 1);
      `checkd(wd.big[0] > (1024'h1 << 1020), 1);
      `checkd(wd.big[1] < 1024'd10, 1);
      `checkd(wd.big[2] == wd.big[1] + 1024'd1, 1);
    end

    wo = new;
    repeat (3) begin
      ok = wo.randomize();
      `checkd(ok, 1);
      `checkd(wo.a[0] > (100'h1 << 96), 1);
      `checkd(wo.a[1] == wo.a[0] + 100'd1, 1);
      `checkd(wo.a[2] < 100'd1000, 1);
      `checkd(wo.a[3] == ~wo.a[2], 1);
      `checkd(wo.b[0] == {1'b1, 64'h0}, 1);
      `checkd(wo.b[1] == 65'h0_ffff_ffff_ffff_ffff, 1);
      `checkd(wo.s[0] < 0, 1);
      `checkd(wo.s[1] == wo.s[0] - 130'sd5, 1);
      `checkd(wo.s[2] > 0, 1);
    end

    rd = new;
    repeat (3) begin
      ok = rd.randomize();
      `checkd(ok, 1);
      `checkd(int'(rd.rs[0]) + int'(rd.rs[1]) + int'(rd.rs[2]) + int'(rd.rs[3]), 20);
      `checkd(int'(rd.rp[0]) * int'(rd.rp[1]) * int'(rd.rp[2]), 24);
      `checkd(rd.ra[0] & rd.ra[1] & rd.ra[2], 8'h0f);
      `checkd(rd.ro[0] | rd.ro[1] | rd.ro[2], 8'hf0);
      `checkd((rd.ro[0] | rd.ro[1] | rd.ro[2]) & 8'h30, 8'h30);
      `checkd(rd.rx[0] ^ rd.rx[1] ^ rd.rx[2], 8'h55);
      `checkd(rd.rx[0], 8'h11);
    end

    b = new;
    ok = b.randomize();
    `checkd(ok, 1);
    `checkd(16'(b.whole[0]) + 16'(b.whole[1]) + 16'(b.whole[2]), 30);
    `checkd(b.elems[1], 2);

    la = new;
    la.n = 16;
    la.tbl = new[la.n];
    foreach (la.tbl[i]) la.tbl[i] = 16'(i * 3 + 1);
    seen.delete();
    repeat (4) begin
      ok = la.randomize();
      `checkd(ok, 1);
      `checkd(la.idx.size(), la.n);
      `checkd(la.idx[la.n - 1] < la.n && la.idx[la.n - 1] > 0, 1);
      `checkd(la.idx[la.n - 1] != la.idx[la.n - 2], 1);
      `checkd(la.k < 3, 1);
      `checkd(la.y[la.n - 1 - la.k], 10);
      foreach (la.idx[i]) begin
        `checkd(la.y[i], la.tbl[la.idx[i]]);
        seen[la.idx[i]] = 1;
      end
    end
    `checkd(seen.num() >= la.n / 4, 1);

    od = new;
    repeat (8) begin
      ok = od.randomize();
      `checkd(ok, 1);
      `checkd(od.q.size() >= 2 && od.q.size() <= 4, 1);
      `checkd(od.q[od.q.size() - 1] > od.q[0], 1);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
