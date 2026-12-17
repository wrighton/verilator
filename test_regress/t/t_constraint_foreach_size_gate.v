// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A conjunct of a 'foreach' over a queue or dynamic array whose size is solved, which reads a
// solved size under a condition, or for the elements a shrinking array keeps

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Under a state condition in the body
class StateGuard;
  rand bit [6:0] q[$];
  rand bit [6:0] d[];
  rand bit [6:0] x;
  bit en;
  int target;
  constraint c {
    q.size() inside {[1 : 16]};
    d.size() inside {[1 : 16]};
    foreach (q[i]) {
      if (en) q.size() == target;
      else q.size() == 2;
      q[i] == x;
    }
    foreach (d[i]) en -> ((d.size() == target) && (d[i] == x));
  }
endclass

// A size of 0, which the elements before the call do not prevent
class ToZero;
  rand bit [6:0] q[$];
  rand bit [6:0] x;
  int target;
  constraint c {
    q.size() == 0;
    foreach (q[i]) {
      q.size() == target;
      q[i] == x;
    }
  }
endclass

// Under a condition on the index, for the elements a shrinking array keeps
class IndexGuard;
  rand bit [6:0] q[$];
  constraint c {
    q.size() inside {[1 : 3]};
    foreach (q[i]) {
      if (i == 3) q.size() == 4;
      if (i == 0) q[i] == 7'd1;
    }
  }
endclass

// Reading only the index, for the elements a shrinking queue or dynamic array drops
class IndexOnly;
  rand bit [6:0] q[$];
  rand bit [6:0] d[];
  constraint c {
    q.size() == 1;
    foreach (q[i]) i == 0;
    d.size() == 1;
    foreach (d[i]) i == 0;
  }
endclass

// Reading only the index and the size of a row, which is not an element of the array, for the
// rows a shrinking array drops
class RowSize;
  rand bit [6:0] d[][];
  constraint c {
    d.size() == 1;
    foreach (d[i]) d[i].size() == 2 - i;
  }
endclass

// Reading only the index in a conjunct of an integral type, holding where it is not zero: wider
// than one bit, so left as it is (a guard on the width, holding also without the gating)
class IndexValue;
  rand bit [6:0] q[$];
  constraint c {
    q.size() == 1;
    foreach (q[i]) (32'd2 + i);
  }
endclass

// The size of another array
class Other;
  rand bit [6:0] q[$];
  rand bit [6:0] r[$];
  constraint c {
    q.size() inside {[1 : 8]};
    r.size() inside {[1 : 8]};
    foreach (q[i]) (r.size() == 2) && (q[i] < 9);
  }
endclass

// In a 'foreach' in another
class Nested;
  rand bit [6:0] q[$];
  rand bit [6:0] p[$];
  constraint c {
    q.size() inside {[1 : 8]};
    p.size() == 1;
    foreach (q[i]) foreach (p[j]) q.size() == 2;
  }
endclass

// A shrink that drops the only inner array holding elements
class Rows;
  rand bit [6:0] qq[$][$];
  rand bit [6:0] dd[][];
  rand bit [6:0] x;
  int want;
  constraint c {
    qq.size() == want;
    dd.size() == want;
    foreach (qq[i, j]) (qq.size() == want + 1) && (qq[i][j] == x);
    foreach (dd[i, j]) (dd.size() == want + 1) && (dd[i][j] == x);
  }
endclass

// Items reading neither the array nor the index, or only the index, which hold once for each
// element the array is given (IEEE 1800-2023 18.5.7.1); under a condition, soft, and over a
// dynamic array
class UnreadItem;
  rand bit [7:0] q[$];
  rand bit [7:0] w;
  constraint c_size {q.size() inside {[0 : 2]};}
  constraint c_each {foreach (q[i]) w == 5;}
endclass

class IndexItem;
  rand bit [7:0] q[$];
  rand int v;
  constraint c_size {q.size() inside {[0 : 3]};}
  constraint c_each {
    v inside {[0 : 9]};
    foreach (q[i]) v > i;
  }
endclass

class CondItem;
  rand bit [7:0] q[$];
  rand bit [7:0] w;
  bit en;
  constraint c_size {q.size() inside {[0 : 2]};}
  constraint c_each {
    if (en) {
      foreach (q[i]) w == 5;
    }
  }
endclass

class ImplItem;
  rand bit [7:0] q[$];
  rand bit [7:0] w;
  rand bit en;
  constraint c_size {q.size() inside {[0 : 2]};}
  constraint c_each {
    en -> {
      foreach (q[i]) w == 5;
    }
  }
endclass

class SoftItem;
  rand bit [7:0] q[$];
  rand bit [7:0] s;
  constraint c_size {q.size() inside {[0 : 2]};}
  constraint c_each {foreach (q[i]) soft s == 7;}
endclass

class FalseItem;
  rand bit [7:0] q[$];
  constraint c_size {q.size() inside {[0 : 2]};}
  constraint c_each {foreach (q[i]) 1'b0;}
endclass

class ItemKinds;
  rand bit [7:0] q[$];
  rand bit [7:0] d[];
  rand bit [7:0] w;
  rand bit [7:0] x;
  rand bit [7:0] y;
  rand bit [7:0] s;
  rand bit [7:0] e;
  bit en = 1'b1;
  constraint c_size {
    q.size() inside {[0 : 2]};
    d.size() inside {[0 : 2]};
  }
  constraint c_each {
    if (en) {foreach (q[i]) w == 5;}
    if (!en) {x == 0;} else {foreach (q[i]) x == 3;}
    en -> {foreach (q[i]) y == 4;}
    foreach (q[i]) soft s == 7;
    foreach (d[i]) e == 9;
  }
endclass

module t;
  initial begin
    automatic StateGuard sg = new;
    automatic ToZero tz = new;
    automatic IndexGuard ig = new;
    automatic Other ot = new;
    automatic Rows rw = new;
    automatic Nested ns = new;
    automatic IndexOnly io = new;
    automatic RowSize rs = new;
    automatic IndexValue iv = new;
    automatic bit [30:0] sq[$];
    automatic bit [6:0] blank[$];
    automatic int ok;
    automatic UnreadItem ui = new;
    automatic IndexItem ii = new;
    automatic ItemKinds ik = new;
    automatic CondItem ci = new;
    automatic ImplItem mi = new;
    automatic SoftItem si = new;
    automatic FalseItem fi = new;
    automatic int unheld = 0;
    for (int k = 0; k < 16; ++k) begin
      sg.en = k[0];
      sg.target = 4 + k % 8;
      if (k[1]) begin
        sg.q = '{1, 2, 3};
        sg.d = new[3];
      end else begin
        sg.q.delete();
        sg.d.delete();
      end
      ok = sg.randomize();
      `checkd(ok, 1);
      `checkd(sg.q.size(), sg.en ? sg.target : 2);
      foreach (sg.q[i]) `checkd(sg.q[i], sg.x);
      if (sg.en) begin
        `checkd(sg.d.size(), sg.target);
        foreach (sg.d[i]) `checkd(sg.d[i], sg.x);
      end
      tz.target = 4 + k % 8;
      tz.q = '{1, 2, 3, 4, 5};
      ok = tz.randomize();
      `checkd(ok, 1);
      `checkd(tz.q.size(), 0);
      ig.q = '{1, 2, 3, 4, 5};
      ok = ig.randomize();
      `checkd(ok, 1);
      `checkd(ig.q.size() inside {[1 : 3]}, 1'b1);
      `checkd(ig.q[0], 1);
      io.q = '{1, 2, 3};
      io.d = new[3];
      ok = io.randomize();
      `checkd(ok, 1);
      `checkd(io.q.size(), 1);
      `checkd(io.d.size(), 1);
      rs.d = new[4];
      ok = rs.randomize();
      `checkd(ok, 1);
      `checkd(rs.d.size(), 1);
      `checkd(rs.d[0].size(), 2);
      iv.q = '{42};
      ok = iv.randomize();
      `checkd(ok, 1);
      `checkd(iv.q.size(), 1);
      // std::randomize() resizes, then randomizes the elements, its constraints left as they
      // are (a guard on that path, holding also without the gating)
      sq.delete();
      ok = std::randomize(sq) with {
        sq.size() == 8;
        foreach (sq[i]) i < 8;
      };
      `checkd(ok, 1);
      `checkd(sq.size(), 8);
      `checkd(sq.or() != 0, 1'b1);
      ot.q.delete();
      ot.r.delete();
      ok = ot.randomize();
      `checkd(ok, 1);
      `checkd(ot.r.size(), 2);
      ns.q.delete();
      ns.p.delete();
      ok = ns.randomize();
      `checkd(ok, 1);
      `checkd(ns.q.size(), 2);
      `checkd(ns.p.size(), 1);
      rw.want = 1;
      rw.qq.delete();
      repeat (3) rw.qq.push_back(blank);
      rw.qq[1] = '{101, 102};
      rw.dd = new[3];
      rw.dd[1] = new[2];
      ok = rw.randomize();
      `checkd(ok, 1);
      `checkd(rw.qq.size(), 1);
      `checkd(rw.qq[0].size(), 0);
      `checkd(rw.dd.size(), 1);
      `checkd(rw.dd[0].size(), 0);
    end
    for (int i = 0; i < 200; ++i) begin
      ok = ui.randomize();
      `checkd(ok, 1);
      if (ui.q.size() != 0) `checkd(ui.w, 5)
      else if (ui.w != 5)++unheld;
      ok = ii.randomize();
      `checkd(ok, 1);
      if (ii.q.size() != 0) `checkd(ii.v >= ii.q.size(), 1'b1)
      ok = ik.randomize();
      `checkd(ok, 1);
      if (ik.q.size() != 0) begin
        `checkd(ik.w, 5);
        `checkd(ik.x, 3);
        `checkd(ik.y, 4);
        `checkd(ik.s, 7);
      end
      if (ik.d.size() != 0) `checkd(ik.e, 9)
      ci.en = 1'b1;
      ok = ci.randomize();
      `checkd(ok, 1);
      if (ci.q.size() != 0) `checkd(ci.w, 5)
      ok = mi.randomize();
      `checkd(ok, 1);
      if (mi.en && mi.q.size() != 0) `checkd(mi.w, 5)
      ok = si.randomize();
      `checkd(ok, 1);
      if (si.q.size() != 0) `checkd(si.s, 7)
      fi.q = '{1};
      ok = fi.randomize();
      `checkd(ok, 1);
      `checkd(fi.q.size(), 0);
    end
    // With no element, the items hold for none, so do not hold the values
    `checkd(unheld > 0, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
