// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A null rand class handle has no object, so the constraints of its object do not apply (IEEE
// 1800-2023 18.4), and a constraint reading a member through it is an evaluation error that
// fails randomize() (IEEE 1800-2023 18.5.12)

class A;
  rand bit [6:0] x;
  constraint c_a {x < 7'd100;}
endclass

// The constraints of a null handle's object, solved by the object holding it
class B;
  rand bit [6:0] y;
  rand A a;
  constraint c_b {y > 7'd5;}
endclass

// A cycle of classes, the handle closing it null
typedef class D;
class C;
  rand bit [6:0] x;
  rand D d;
  constraint c_c {x inside {[1 : 9]};}
endclass
class D;
  rand bit [6:0] y;
  rand C c;
  constraint c_d {y inside {[3 : 7]};}
endclass

// A constraint reading a member through the handle
class R;
  rand bit [6:0] x;
  rand A a;
  constraint c_r {
    x < 7'd9;
    a.x > 7'd4;
  }
endclass

// A member of a class with rand_mode, read through the handle, with no read of it while null
class RM;
  rand bit [6:0] x;
  constraint c_x {x < 7'd50;}
endclass
class RMHolder;
  rand RM rm;
  rand bit [6:0] z;
  constraint c_rm {
    rm.x > 7'd3;
    z < 7'd9;
  }
endclass

// Reads through the handle under guards without random variables, read only while they hold
class GObj;
  rand bit [5:0] x;
endclass
class GMid;
  rand GObj g;
endclass
class IfHolder;
  rand GObj g;
  rand bit [5:0] y;
  bit active;
  constraint c_if {
    y inside {[1 : 63]};
    if (active) y == g.x;
  }
endclass
class SoftIfHolder2;
  rand GObj g;
  rand bit [5:0] y;
  bit active;
  constraint c_if {
    y inside {[1 : 63]};
    if (active) soft y == g.x;
  }
endclass
class ElseHolder;
  rand GObj g;
  rand bit [5:0] y;
  bit active;
  constraint c_if {
    if (active) y == 6'd5;
    else y == g.x;
  }
endclass
class ImplHolder;
  rand GObj g;
  rand bit [5:0] y;
  bit active;
  constraint c_if {
    y inside {[1 : 63]};
    active -> y == g.x;
  }
endclass
class NestedHolder;
  rand GObj g;
  rand bit [5:0] y;
  bit a;
  bit b;
  constraint c_if {
    y inside {[1 : 63]};
    if (a) {
      if (b) y == g.x;
    }
  }
endclass
class MidHolder;
  rand GMid m;
  rand bit [5:0] y;
  bit active;
  constraint c_if {
    y inside {[1 : 63]};
    if (active) y == m.g.x;
  }
endclass
class BothHolder;
  rand GObj g;
  rand bit [5:0] y;
  bit a;
  bit b;
  constraint c_if {
    y inside {[1 : 63]};
    if (a && b) y == g.x;
  }
endclass
// A condition on random variables is no guard: the read is a constraint's
class RandCondHolder;
  rand GObj g;
  rand bit [5:0] y;
  rand bit [5:0] z;
  constraint c_or {if (6'd3 == y || z > 6'd60) z == g.x;}
  constraint c_not {if (!(y > 6'd60)) y != g.x;}
endclass

// Soft constraints in a loop over an array of the object
class Arrays;
  rand bit [6:0] s[2];
  constraint c_s {foreach (s[i]) soft s[i] == 7'd23;}
endclass
class ArraysHolder;
  rand Arrays arr;
  rand bit [7:0] z;
  constraint c_z {z < 5;}
endclass

// The size of an array of the object
class Sized;
  rand bit [3:0] q[$];
  constraint c_q {q.size() == 2;}
endclass
class SizedHolder;
  rand Sized sz;
  rand bit [7:0] z;
  constraint c_z {z < 5;}
endclass

// A soft constraint under a condition of the object
class SoftIf;
  rand bit [7:0] x;
  rand bit [7:0] y;
  constraint c_x {x > 8'd10;}
  constraint c_if {if (x > 10) soft y == 3;}
endclass
class SoftIfHolder;
  rand SoftIf e;
  rand bit [7:0] z;
  constraint c_z {z < 5;}
endclass

// A path of handles, null at each depth
class Mid;
  rand A a;
endclass
class Top;
  rand Mid mid;
  rand bit [7:0] z;
  constraint c_z {z < 5;}
endclass

// A ring through a struct and a handle, the handle null
typedef class MB;
typedef struct {rand MB h;} SM;
class MA;
  rand bit [6:0] x;
  rand SM s;
  int pre_count;
  constraint c_ma {x < 7'd100;}
  function void pre_randomize();
    ++pre_count;
  endfunction
endclass
class MB;
  rand bit [6:0] y;
  rand MA a;
  int pre_count;
  constraint c_mb {y > 7'd5;}
  function void pre_randomize();
    ++pre_count;
  endfunction
endclass

// A state member, not rand, read through the handle: an evaluation error too while null,
// unless a guard keeps the read out
class StObj;
  bit [6:0] st;
  StObj next;
  real r;
  int q[$];
  string nm;
endclass
class StHolder;
  rand bit [6:0] x;
  rand StObj s;
  constraint c_st {x == s.st + 7'd1;}
endclass
class StAll;
  rand bit x;
  rand StObj s;
  constraint c_st {s.st == 7'd5;}
endclass
class StIf;
  rand bit x;
  rand StObj s;
  bit en;
  constraint c_st {if (en) s.st == 7'd5;}
endclass
class StImpl;
  rand bit x;
  rand StObj s;
  constraint c_st {(s != null) -> s.st == 7'd5;}
endclass
class StNext;
  rand bit x;
  rand StObj s;
  constraint c_st {s.next.st == 7'd2;}
endclass
class StTypes;
  rand int x;
  rand int y;
  rand int z;
  rand StObj s;
  constraint c_r {x == int'(s.r);}
  constraint c_q {y == s.q.size();}
  constraint c_nm {z == s.nm.len();}
endclass
class StTypesIf;
  rand int x;
  rand int y;
  rand int z;
  rand StObj s;
  bit en;
  constraint c_r {if (en) x == int'(s.r);}
  constraint c_q {if (en) y == s.q.size();}
  constraint c_nm {if (en) z == s.nm.len();}
endclass
class StArray;
  rand bit [6:0] x;
  rand StObj sa[2];
  constraint c_st {x == sa[1].st;}
endclass

module t;
  initial begin
    automatic int ok;
    begin
      automatic B b = new;
      repeat (3) begin
        ok = b.randomize();
        `checkd(ok, 1);
        `checkd(b.y > 7'd5, 1'b1);
      end
      b.a = new;
      ok = b.randomize();
      `checkd(ok, 1);
      `checkd(b.a.x < 7'd100, 1'b1);
    end
    begin
      automatic C c = new;
      ok = c.randomize();
      `checkd(ok, 1);
      `checkd(c.x inside {[1 : 9]}, 1'b1);
      c.d = new;
      ok = c.randomize();
      `checkd(ok, 1);
      `checkd(c.d.y inside {[3 : 7]}, 1'b1);
    end
    begin
      automatic R r = new;
      ok = r.randomize();
      `checkd(ok, 0);
      ok = r.randomize() with {x == 7'd3;};
      `checkd(ok, 0);
      r.a = new;
      ok = r.randomize();
      `checkd(ok, 1);
      `checkd(r.a.x > 7'd4 && r.a.x < 7'd100, 1'b1);
      `checkd(r.x < 7'd9, 1'b1);
    end
    begin
      automatic RM other = new;
      automatic RMHolder rh = new;
      other.x.rand_mode(0);
      ok = rh.randomize();
      `checkd(ok, 0);
      rh.rm = new;
      ok = rh.randomize();
      `checkd(ok, 1);
      `checkd(rh.rm.x > 7'd3 && rh.rm.x < 7'd50, 1'b1);
      `checkd(rh.z < 7'd9, 1'b1);
    end
    begin
      automatic IfHolder ih = new;
      automatic SoftIfHolder2 sh = new;
      automatic ElseHolder eh = new;
      automatic ImplHolder mh = new;
      automatic NestedHolder nh = new;
      automatic MidHolder dh = new;
      automatic RandCondHolder rch = new;
      automatic BothHolder bh = new;
      ih.active = 1'b0;
      ok = ih.randomize();
      `checkd(ok, 1);
      ih.active = 1'b1;
      ok = ih.randomize();
      `checkd(ok, 0);
      ih.g = new;
      ok = ih.randomize();
      `checkd(ok, 1);
      `checkd(ih.y, ih.g.x);
      sh.active = 1'b0;
      ok = sh.randomize();
      `checkd(ok, 1);
      sh.active = 1'b1;
      ok = sh.randomize();
      `checkd(ok, 0);
      eh.active = 1'b1;
      ok = eh.randomize();
      `checkd(ok, 1);
      `checkd(eh.y, 6'd5);
      eh.active = 1'b0;
      ok = eh.randomize();
      `checkd(ok, 0);
      mh.active = 1'b0;
      ok = mh.randomize();
      `checkd(ok, 1);
      mh.active = 1'b1;
      ok = mh.randomize();
      `checkd(ok, 0);
      nh.a = 1'b1;
      nh.b = 1'b0;
      ok = nh.randomize();
      `checkd(ok, 1);
      nh.a = 1'b0;
      nh.b = 1'b1;
      ok = nh.randomize();
      `checkd(ok, 1);
      nh.a = 1'b1;
      ok = nh.randomize();
      `checkd(ok, 0);
      dh.m = new;
      dh.active = 1'b0;
      ok = dh.randomize();
      `checkd(ok, 1);
      dh.active = 1'b1;
      ok = dh.randomize();
      `checkd(ok, 0);
      dh.m.g = new;
      ok = dh.randomize();
      `checkd(ok, 1);
      `checkd(dh.y, dh.m.g.x);
      bh.a = 1'b1;
      bh.b = 1'b0;
      ok = bh.randomize();
      `checkd(ok, 1);
      bh.b = 1'b1;
      ok = bh.randomize();
      `checkd(ok, 0);
      ok = rch.randomize();
      `checkd(ok, 0);
      rch.g = new;
      ok = rch.randomize();
      `checkd(ok, 1);
    end
    begin
      automatic ArraysHolder ah = new;
      ok = ah.randomize();
      `checkd(ok, 1);
      `checkd(ah.z < 5, 1'b1);
      ah.arr = new;
      ok = ah.randomize();
      `checkd(ok, 1);
      `checkd(ah.arr.s[0], 23);
      `checkd(ah.arr.s[1], 23);
    end
    begin
      automatic SizedHolder zh = new;
      ok = zh.randomize();
      `checkd(ok, 1);
      `checkd(zh.z < 5, 1'b1);
    end
    begin
      automatic SoftIfHolder sh = new;
      ok = sh.randomize();
      `checkd(ok, 1);
      sh.e = new;
      ok = sh.randomize();
      `checkd(ok, 1);
      `checkd(sh.e.x > 8'd10, 1'b1);
      `checkd(sh.e.y, 3);
    end
    begin
      automatic Top tp = new;
      ok = tp.randomize();
      `checkd(ok, 1);
      tp.mid = new;
      ok = tp.randomize();
      `checkd(ok, 1);
      tp.mid.a = new;
      ok = tp.randomize();
      `checkd(ok, 1);
      `checkd(tp.mid.a.x < 7'd100, 1'b1);
    end
    begin
      automatic MA ma = new;
      automatic MB mb = new;
      ma.s.h = mb;
      ok = ma.randomize();
      `checkd(ok, 1);
      `checkd(ma.pre_count, 1);
      `checkd(mb.pre_count, 1);
      `checkd(ma.x < 7'd100, 1'b1);
      `checkd(mb.y > 7'd5, 1'b1);
    end
    begin
      automatic StHolder sh = new;
      automatic StAll sl = new;
      automatic StIf si = new;
      automatic StImpl sm = new;
      automatic StNext sn = new;
      automatic StArray sa = new;
      automatic StTypes st = new;
      automatic StTypesIf sti = new;
      ok = sh.randomize();
      `checkd(ok, 0);
      sh.s = new;
      sh.s.st = 7'd8;
      ok = sh.randomize();
      `checkd(ok, 1);
      `checkd(sh.x, 9);
      ok = sl.randomize();
      `checkd(ok, 0);
      sl.s = new;
      sl.s.st = 7'd5;
      ok = sl.randomize();
      `checkd(ok, 1);
      si.en = 1'b0;
      ok = si.randomize();
      `checkd(ok, 1);
      si.en = 1'b1;
      ok = si.randomize();
      `checkd(ok, 0);
      ok = sm.randomize();
      `checkd(ok, 1);
      sm.s = new;
      sm.s.st = 7'd4;
      ok = sm.randomize();
      `checkd(ok, 0);
      sm.s.st = 7'd5;
      ok = sm.randomize();
      `checkd(ok, 1);
      sn.s = new;
      ok = sn.randomize();
      `checkd(ok, 0);
      sn.s.next = new;
      sn.s.next.st = 7'd2;
      ok = sn.randomize();
      `checkd(ok, 1);
      ok = sa.randomize();
      `checkd(ok, 0);
      sa.sa[1] = new;
      sa.sa[1].st = 7'd6;
      ok = sa.randomize();
      `checkd(ok, 1);
      `checkd(sa.x, 6);
      ok = st.randomize();
      `checkd(ok, 0);
      st.s = new;
      st.s.r = 4.0;
      st.s.q = '{1, 2, 3};
      st.s.nm = "abcde";
      ok = st.randomize();
      `checkd(ok, 1);
      `checkd(st.x, 4);
      `checkd(st.y, 3);
      `checkd(st.z, 5);
      sti.en = 1'b0;
      ok = sti.randomize();
      `checkd(ok, 1);
      sti.en = 1'b1;
      ok = sti.randomize();
      `checkd(ok, 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
