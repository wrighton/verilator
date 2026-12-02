// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Base;
  rand bit [3:0] q;
endclass

// Arrays sized by the constraints of classes extending another, randomized by 'randomize()
// with' through a handle of the other
class Dyn extends Base;
  rand bit [3:0] da[];
  int pre_count;
  int post_count;
  constraint c_da {
    da.size() == 3;
    da[1] == 4'd2;
  }
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

class Que extends Base;
  rand bit [3:0] qu[$];
  constraint c_qu {
    qu.size() == 2;
    qu[0] == 4'd7;
  }
endclass

class SizeOnly extends Base;
  rand bit [3:0] so[];
  constraint c_so {so.size() inside {[2 : 4]};}
endclass

class Mid extends Base;
  rand bit [3:0] ma[];
endclass

// Sizing the array of a class it extends
class Leaf extends Mid;
  constraint c_ma {
    ma.size() == 4;
    foreach (ma[i]) ma[i] == 4'(i);
  }
endclass

// Extending one sizing an array, sizing none of its own
class DynSub extends Dyn;
  constraint c_q {q < 4'd8;}
endclass

class NoSize extends Base;
  rand bit [3:0] z;
  constraint c_z {z == 4'd1;}
endclass

// The with clause sizing arrays of the class of the handle too
class Sized;
  rand bit [3:0] ba[];
  rand bit [3:0] bb[];
  rand bit [3:0] r;
endclass

// Sizing its own array in a solve before its final solve
class SizedDer extends Sized;
  rand bit [3:0] dd[];
  constraint c_dd {
    dd.size() == 2;
    foreach (dd[i]) dd[i] == 4'(i + 1);
  }
endclass

// Relating the size of its own array to one the with clause sizes
class SizedRel extends Sized;
  rand bit [3:0] dd[];
  int pre_count;
  int post_count;
  constraint c_dd {dd.size() == ba.size() + 1;}
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

// Resizing its own array after its only solve
class SizedAfter extends Sized;
  rand bit [3:0] dd[];
  int pre_count;
  int post_count;
  constraint c_dd {dd.size() inside {[1 : 2]};}
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

// Randomizing another object through a handle of the class from pre_randomize
class SizedNest extends SizedDer;
  Sized other;
  function void pre_randomize();
    int nested_ok;
    if (other != null) begin
      nested_ok = other.randomize() with {ba.size() == 1;};
      `checkd(nested_ok, 1);
    end
  endfunction
endclass

// A rand object member, whose callbacks a call randomizing the object holding it runs
class Inner;
  rand bit [3:0] v;
  int pre_count;
  int post_count;
  function void pre_randomize();
    ++pre_count;
  endfunction
  function void post_randomize();
    ++post_count;
  endfunction
endclass

class Holder;
  rand Inner in;
  rand bit [3:0] ba[];
  function new();
    in = new;
  endfunction
endclass

class HolderDer extends Holder;
  rand bit [3:0] dd[];
  constraint c_dd {dd.size() == ba.size() + 2;}
endclass

module t;
  initial begin
    automatic Dyn d = new;
    automatic Que qe = new;
    automatic SizeOnly so = new;
    automatic Leaf lf = new;
    automatic DynSub ds = new;
    automatic NoSize ns = new;
    automatic SizedDer sd = new;
    automatic SizedDer sd2 = new;
    automatic SizedRel sr = new;
    automatic SizedAfter sa = new;
    automatic SizedNest sn = new;
    automatic SizedDer sfresh = new;
    automatic Sized sz;
    automatic HolderDer hd = new;
    automatic Holder hh;
    automatic int n = 4;
    automatic bit rel_seen[int];
    automatic Base b;
    automatic bit [3:0] lim = 4'd3;
    automatic int ok;
    automatic bit seen[int];
    for (int i = 1; i <= 10; ++i) begin
      b = d;
      ok = b.randomize() with {q == 4'd5;};
      `checkd(ok, 1);
      `checkd(d.q, 5);
      `checkd(d.da.size(), 3);
      `checkd(d.da[1], 2);
      `checkd(d.pre_count, i);
      `checkd(d.post_count, i);
      b = qe;
      ok = b.randomize() with {q == 4'd6;};
      `checkd(ok, 1);
      `checkd(qe.qu.size(), 2);
      `checkd(qe.qu[0], 7);
      b = so;
      ok = b.randomize() with {q == 4'd7;};
      `checkd(ok, 1);
      `checkd(so.so.size() inside {[2 : 4]}, 1'b1);
      seen[so.so.size()] = 1'b1;
      b = lf;
      ok = b.randomize() with {q == 4'd8;};
      `checkd(ok, 1);
      `checkd(lf.ma.size(), 4);
      `checkd(lf.ma[3], 3);
      b = ds;
      ok = b.randomize() with {q == lim;};
      `checkd(ok, 1);
      `checkd(ds.q, 3);
      `checkd(ds.da.size(), 3);
      b = ns;
      ok = b.randomize() with {q == 4'd9;};
      `checkd(ok, 1);
      `checkd(ns.z, 1);
    end
    `checkd(seen.size() > 1, 1'b1);
    // Test: infeasible, keeping the array sizes
    b = d;
    d.q = 4'd11;
    ok = b.randomize() with {
      q == 4'd5;
      q == 4'd6;
    };
    `checkd(ok, 0);
    `checkd(d.da.size(), 3);
    // Test: the with clause sizing an array of the class of the handle, and its elements
    sz = sd;
    ok = sz.randomize() with {
      ba.size() == 3;
      foreach (ba[i]) ba[i] == 4'(i + 5);
    };
    `checkd(ok, 1);
    `checkd(sd.ba.size(), 3);
    `checkd(sd.ba[2], 7);
    `checkd(sd.dd.size(), 2);
    `checkd(sd.dd[1], 2);
    // Test: another call sizing another array
    ok = sz.randomize() with {bb.size() == 4;};
    `checkd(ok, 1);
    `checkd(sd.bb.size(), 4);
    `checkd(sd.ba.size(), 3);
    // Test: a soft constraint of the call
    ok = sz.randomize() with {soft r == 4'd2;};
    `checkd(ok, 1);
    `checkd(sd.r, 2);
    // Test: a distribution of the call
    for (int i = 0; i < 20; ++i) begin
      ok = sz.randomize() with {r dist {4'd1 := 1, 4'd2 := n};};
      `checkd(ok, 1);
      `checkd(sd.r inside {4'd1, 4'd2}, 1'b1);
    end
    // Test: a size the call captures
    ok = sz.randomize() with {ba.size() == n;};
    `checkd(ok, 1);
    `checkd(sd.ba.size(), 4);
    // Test: infeasible sizes, keeping the sizes
    ok = sz.randomize() with {
      ba.size() == 2;
      ba.size() == 3;
    };
    `checkd(ok, 0);
    `checkd(sd.ba.size(), 4);
    `checkd(sd.dd.size(), 2);
    // Test: a class relating the size of its own array to the one the call sizes
    sz = sr;
    for (int i = 0; i < 20; ++i) begin
      ok = sz.randomize() with {ba.size() inside {[2 : 3]};};
      `checkd(ok, 1);
      `checkd(sr.ba.size() inside {[2 : 3]}, 1'b1);
      `checkd(sr.dd.size(), sr.ba.size() + 1);
      rel_seen[sr.ba.size()] = 1'b1;
    end
    `checkd(rel_seen.size(), 2);
    `checkd(sr.pre_count, 20);
    `checkd(sr.post_count, 20);
    // Test: a class resizing its own array after its only solve
    sz = sa;
    ok = sz.randomize() with {
      ba.size() == 2;
      foreach (ba[i]) ba[i] == 4'(i + 9);
    };
    `checkd(ok, 1);
    `checkd(sa.ba.size(), 2);
    `checkd(sa.ba[1], 10);
    `checkd(sa.dd.size() inside {[1 : 2]}, 1'b1);
    `checkd(sa.pre_count, 1);
    `checkd(sa.post_count, 1);
    // Test: randomizing another object through a handle of the class from pre_randomize
    sn.other = sd2;
    sz = sn;
    ok = sz.randomize() with {ba.size() == 2;};
    `checkd(ok, 1);
    `checkd(sn.ba.size(), 2);
    `checkd(sn.dd.size(), 2);
    `checkd(sd2.ba.size(), 1);
    `checkd(sd2.dd.size(), 2);
    // Test: the callbacks of a rand object member
    hh = hd;
    ok = hh.randomize() with {ba.size() == 1;};
    `checkd(ok, 1);
    `checkd(hd.dd.size(), 3);
    `checkd(hd.in.pre_count, 1);
    `checkd(hd.in.post_count, 1);
    // Test: naming the variables to randomize, the others keeping their values
    sz = sd;
    sd.r = 4'd1;
    sd.bb = new[1];
    ok = sz.randomize(r) with {r == 4'd9;};
    `checkd(ok, 1);
    `checkd(sd.r, 9);
    `checkd(sd.ba.size(), 4);
    `checkd(sd.bb.size(), 1);
    `checkd(sd.dd.size(), 2);
    // Test: naming other variables, an array of the object's class it sizes not matching
    sz = sfresh;
    ok = sz.randomize(r) with {r == 4'd9;};
    `checkd(ok, 0);
    `checkd(sfresh.dd.size(), 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
