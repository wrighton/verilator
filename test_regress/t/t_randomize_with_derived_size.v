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

// Arrays of a rand member object, the with clause sizing them
class Elem;
  rand bit b;
endclass

class Pool;
  rand Elem eq[$];
  rand bit [3:0] iq[$];
  rand bit [3:0] free[$];
  constraint c_eq {eq.size() <= 2;}
  constraint c_iq {iq.size() <= 3;}
endclass

class Owner;
  rand Pool p;
  function new();
    p = new;
  endfunction
endclass

class OwnerDer extends Owner;
  rand bit [7:0] arr[];
  constraint c_arr {arr.size() == 2;}
endclass

// Of a class not constraining the size of its array
class Bag;
  rand bit [7:0] q[$];
  constraint c_q {foreach (q[i]) q[i] == 8'(i + 1);}
endclass

class BagOwner;
  rand Bag b;
  function new();
    b = new;
  endfunction
endclass

// Resizing its own array after its only solve
class BagOwnerDer extends BagOwner;
  rand bit [7:0] arr[];
  constraint c_arr {arr.size() == 2;}
endclass

// Constraining the elements of its array, which only the with clause sizes
class Elems;
  rand bit [7:0] fq[$];
  constraint c_fq {foreach (fq[i]) fq[i] == 8'(i + 1);}
endclass

class ElemsDer extends Elems;
  rand bit [7:0] arr[];
  constraint c_arr {arr.size() == 2;}
endclass

// Solving only the sizes of the elements of an array of arrays, so with no solve of sizes
// before its final solve
class BagOwnerElems extends BagOwner;
  rand int f[3][];
  constraint c_f {foreach (f[i]) f[i].size() inside {[1 : 3]};}
endclass

// Members of new elements of arrays of structs, constrained by 'randomize() with' through a
// base handle
typedef struct {
  rand bit [6:0] x;
  rand bit [14:0] y;
} pt_t;

class Pts;
  rand pt_t pv[];
  rand pt_t pq[$];
  constraint c_size {
    pv.size() == 3;
    pq.size() == 2;
  }
endclass

// Sizing its own array, and constraining members of the elements of the others
class PtsDer extends Pts;
  rand bit [3:0] pe[];
  constraint c_pe {
    pe.size() == 2;
    pv[1].y == 15'd77;
    foreach (pv[i]) pv[i].y < 15'd100;
  }
endclass

// Calls through handles of two classes of one chain, randomizing one object
class Chain;
  rand bit [14:0] ca[];
  rand bit [8:0] cs;
endclass

class ChainMid extends Chain;
endclass

class ChainLeaf extends ChainMid;
  rand bit [3:0] ce[];
  constraint c_ce {ce.size() == 2;}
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
    automatic Owner ow = new;
    automatic OwnerDer od = new;
    automatic Owner oh;
    automatic Owner owners[2];
    automatic int over_max = 1048577;
    automatic BagOwnerDer bd = new;
    automatic BagOwner bo;
    automatic bit bag_seen[int];
    automatic ElemsDer ed = new;
    automatic Elems el;
    automatic BagOwnerElems be = new;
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
    // Test: the with clause sizing arrays of a rand member object, of its class constraints or
    // not, through a handle of a class others extending it constrain arrays
    owners[0] = ow;
    owners[1] = od;
    foreach (owners[k]) begin
      for (int s = 0; s <= 2; ++s) begin
        owners[k].p.eq.delete();
        repeat (5) begin
          automatic Elem e = new;
          owners[k].p.eq.push_back(e);
        end
        owners[k].p.iq = '{4'd1, 4'd2, 4'd3, 4'd4, 4'd5};
        oh = owners[k];
        ok = oh.randomize() with {
          p.eq.size() == s;
          p.iq.size() == s + 1;
          p.free.size() == 4 - s;
          foreach (p.free[i]) p.free[i] == 4'(i + s);
        };
        `checkd(ok, 1);
        `checkd(owners[k].p.eq.size(), s);
        `checkd(owners[k].p.iq.size(), s + 1);
        `checkd(owners[k].p.free.size(), 4 - s);
        `checkd(owners[k].p.free[0], 4'(s));
        `checkd(owners[k].p.free[3 - s], 4'd3);
      end
    end
    `checkd(od.arr.size(), 2);
    // Test: infeasible, keeping the sizes of the arrays of the member object
    oh = od;
    ok = oh.randomize() with {
      p.free.size() == 1;
      p.iq.size() == 1;
      p.iq.size() == 2;
    };
    `checkd(ok, 0);
    `checkd(od.p.iq.size(), 3);
    `checkd(od.p.free.size(), 2);
    // Test: sizes over +verilator+rand+array+max, of the object's array and of the member
    // object's, failing with the sizes kept
    ok = oh.randomize() with {p.free.size() == over_max;};
    `checkd(ok, 0);
    `checkd(od.p.free.size(), 2);
    sz = sd;
    ok = sz.randomize() with {ba.size() == over_max;};
    `checkd(ok, 0);
    `checkd(sd.ba.size(), 4);
    // Test: the with clause sizing the array of a member object whose class does not
    // constrain its size, of an object resizing its own array after its only solve
    bo = bd;
    for (int i = 0; i < 20; ++i) begin
      ok = bo.randomize() with {b.q.size() inside {[3 : 5]};};
      `checkd(ok, 1);
      `checkd(bd.b.q.size() inside {[3 : 5]}, 1'b1);
      `checkd(bd.b.q[bd.b.q.size() - 1], 8'(bd.b.q.size()));
      `checkd(bd.arr.size(), 2);
      bag_seen[bd.b.q.size()] = 1'b1;
    end
    `checkd(bag_seen.size() > 1, 1'b1);
    ok = bo.randomize() with {b.q.size() == 7;};
    `checkd(ok, 1);
    `checkd(bd.b.q.size(), 7);
    `checkd(bd.b.q[6], 8'd7);
    ok = bo.randomize() with {b.q.size() == over_max;};
    `checkd(ok, 0);
    `checkd(bd.b.q.size(), 7);
    // Test: the with clause sizing an array of the object whose elements its class constrains
    el = ed;
    ok = el.randomize() with {fq.size() == 5;};
    `checkd(ok, 1);
    `checkd(ed.fq.size(), 5);
    `checkd(ed.fq[4], 8'd5);
    `checkd(ed.arr.size(), 2);
    // Test: the with clause sizing the array of a member object, of an object solving only the
    // sizes of the elements of an array of arrays
    bo = be;
    for (int i = 0; i < 10; ++i) begin
      ok = bo.randomize() with {b.q.size() == 4;};
      `checkd(ok, 1);
      `checkd(be.b.q.size(), 4);
      `checkd(be.b.q[3], 8'd4);
      foreach (be.f[k]) `checkd(be.f[k].size() inside {[1 : 3]}, 1'b1);
    end
    // Test: members of new elements of arrays of structs, constrained through a base handle,
    // before and once the elements exist. Repeated calls also check that each call keeps its
    // solution for the elements it constrains.
    begin
      automatic Pts pt = new;
      automatic PtsDer pd = new;
      for (int i = 0; i < 4; ++i) begin
        ok = pt.randomize() with {
          pv[0].x == 7'(i + 5);
          pv[2].y == 15'(i + 9);
          pq[1].x == 7'(i + 1);
        };
        `checkd(ok, 1);
        `checkd(pt.pv.size(), 3);
        `checkd(pt.pq.size(), 2);
        `checkd(pt.pv[0].x, 7'(i + 5));
        `checkd(pt.pv[2].y, 15'(i + 9));
        `checkd(pt.pq[1].x, 7'(i + 1));
      end
      // Of a class solving the sizes before its final solve
      pt = pd;
      for (int i = 0; i < 4; ++i) begin
        ok = pt.randomize() with {
          pv[1].x == 7'(i + 3);
          pq[0].y == 15'(i + 20);
        };
        `checkd(ok, 1);
        `checkd(pd.pv.size(), 3);
        `checkd(pd.pq.size(), 2);
        `checkd(pd.pv[1].x, 7'(i + 3));
        `checkd(pd.pv[1].y, 15'd77);
        `checkd(pd.pq[0].y, 15'(i + 20));
        foreach (pd.pv[k]) `checkd(pd.pv[k].y < 15'd100, 1'b1);
        `checkd(pd.pe.size(), 2);
      end
    end
    // Test: calls through handles of two classes of one chain, randomizing one object
    begin
      automatic ChainLeaf cl = new;
      automatic Chain ch = cl;
      automatic ChainMid cm = cl;
      for (int i = 0; i < 2; ++i) begin
        ok = ch.randomize() with {
          ca.size() == 4;
          ca[3] == 15'(i + 54);
          cs == 9'(i + 11);
        };
        `checkd(ok, 1);
        `checkd(cl.ca.size(), 4);
        `checkd(cl.ca[3], 15'(i + 54));
        `checkd(cl.cs, 9'(i + 11));
        `checkd(cl.ce.size(), 2);
        ok = cm.randomize() with {
          ca.size() == 2;
          ca[1] == 15'(i + 706);
          cs == 9'(i + 21);
        };
        `checkd(ok, 1);
        `checkd(cl.ca.size(), 2);
        `checkd(cl.ca[1], 15'(i + 706));
        `checkd(cl.cs, 9'(i + 21));
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
