// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A constraint selecting a member of an object of an array of rand class handles by a state
// index solves that object's member, randomized alone, as a rand member object, or with the
// object holding it through a constraint of that object

class Elem;
  rand bit [7:0] x;
endclass

class Cfg;
  int unsigned k = 1;
endclass

class Queue;
  rand Elem items[$];
  int unsigned k = 1;
  constraint c {items[k].x < 8'd10;}
  function new;
    repeat (3) begin
      Elem e = new;
      items.push_back(e);
    end
  endfunction
endclass

class Dyn;
  rand Elem items[];
  int unsigned k = 1;
  constraint c {items[k].x < 8'd10;}
  function new;
    items = new[3];
    foreach (items[i]) items[i] = new;
  endfunction
endclass

class Fixed;
  rand Elem items[3];
  int unsigned k = 1;
  constraint c {items[k].x < 8'd10;}
  function new;
    foreach (items[i]) items[i] = new;
  endfunction
endclass

// The same, held only by an object constraining them
class GQueue;
  rand Elem items[$];
  int unsigned k = 1;
  constraint c {items[k].x < 8'd10;}
  function new;
    repeat (3) begin
      Elem e = new;
      items.push_back(e);
    end
  endfunction
endclass

class GDyn;
  rand Elem items[];
  int unsigned k = 1;
  constraint c {items[k].x < 8'd10;}
  function new;
    items = new[3];
    foreach (items[i]) items[i] = new;
  endfunction
endclass

class GFixed;
  rand Elem items[3];
  int unsigned k = 1;
  constraint c {items[k].x < 8'd10;}
  function new;
    foreach (items[i]) items[i] = new;
  endfunction
endclass

// Indexed by a state member of an object of a state handle
class CQueue;
  Cfg cfg;
  rand Elem items[$];
  constraint c {items[cfg.k].x == 8'd7;}
  function new;
    cfg = new;
    repeat (3) begin
      Elem e = new;
      items.push_back(e);
    end
  endfunction
endclass

class CDyn;
  Cfg cfg;
  rand Elem items[];
  constraint c {items[cfg.k].x == 8'd8;}
  function new;
    cfg = new;
    items = new[3];
    foreach (items[i]) items[i] = new;
  endfunction
endclass

class CFixed;
  Cfg cfg;
  rand Elem items[3];
  constraint c {items[cfg.k ^ 1].x == 8'd9;}
  function new;
    cfg = new;
    foreach (items[i]) items[i] = new;
  endfunction
endclass

// The same, held only by an object constraining them
class GCQueue;
  Cfg cfg;
  rand Elem items[$];
  constraint c {items[cfg.k].x == 8'd7;}
  function new;
    cfg = new;
    repeat (3) begin
      Elem e = new;
      items.push_back(e);
    end
  endfunction
endclass

class GCDyn;
  Cfg cfg;
  rand Elem items[];
  constraint c {items[cfg.k].x == 8'd8;}
  function new;
    cfg = new;
    items = new[3];
    foreach (items[i]) items[i] = new;
  endfunction
endclass

class GCFixed;
  Cfg cfg;
  rand Elem items[3];
  constraint c {items[cfg.k ^ 1].x == 8'd9;}
  function new;
    cfg = new;
    foreach (items[i]) items[i] = new;
  endfunction
endclass

// Indexed by a state member of the object of a rand handle
class RQueue;
  rand Cfg rc;
  rand Elem items[$];
  constraint c {items[rc.k].x == 8'd6;}
  function new;
    rc = new;
    repeat (3) begin
      Elem e = new;
      items.push_back(e);
    end
  endfunction
endclass

class RFixed;
  rand Cfg rc;
  rand Elem items[3];
  constraint c {items[rc.k].x == 8'd5;}
  function new;
    rc = new;
    foreach (items[i]) items[i] = new;
  endfunction
endclass

// Indexed by a state member of the object of an element of a state handle array
class AQueue;
  Cfg cfgs[2];
  rand Elem items[$];
  constraint c {items[cfgs[1].k].x == 8'd4;}
  function new;
    foreach (cfgs[i]) cfgs[i] = new;
    repeat (3) begin
      Elem e = new;
      items.push_back(e);
    end
  endfunction
endclass

// Holding them as rand members, randomized by their own randomize()
class Member;
  rand Queue q;
  rand Dyn d;
  rand Fixed f;
  function new;
    q = new;
    d = new;
    f = new;
  endfunction
endclass

// Constraining them, so solving their constraints with its own
class Global;
  rand GQueue q;
  rand GDyn d;
  rand GFixed f;
  constraint g {
    q.items[2].x > 8'd200;
    d.items[2].x > 8'd200;
    f.items[2].x > 8'd200;
  }
  function new;
    q = new;
    d = new;
    f = new;
  endfunction
endclass

class GlobalCfg;
  rand GCQueue q;
  rand GCDyn d;
  rand GCFixed f;
  constraint g {
    q.items[2].x > 8'd200;
    d.items[2].x > 8'd200;
    f.items[2].x > 8'd200;
  }
  function new;
    q = new;
    d = new;
    f = new;
  endfunction
endclass

// Elements constrained by the size of their array, which a holder's constraint sizes, so the
// array's own constraints are cloned into the holder's solve: its select by a state member
class Last;
  rand bit b;
endclass

class Sized;
  rand Last st[$];
  int fix = 0;
  constraint c_st {
    foreach (st[i]) st[i].b == (i == st.size() - 1);
    st[fix].b == (st.size() == 1);
  }
endclass

class SizedHolder;
  rand Sized f;
  rand int unsigned n;
  constraint c_n {
    n inside {[1 : 4]};
    f.st.size() == n;
  }
  function new();
    f = new;
  endfunction
endclass

module t;
  initial begin
    automatic Member m = new;
    automatic Global g = new;
    int ok;
    for (int unsigned k = 0; k < 2; ++k) begin
      m.q.k = k;
      m.d.k = k;
      m.f.k = k;
      g.q.k = k;
      g.d.k = k;
      g.f.k = k;
      repeat (8) begin
        ok = m.q.randomize();
        `checkd(ok, 1);
        `checkd(m.q.items[k].x < 10, 1'b1);
        ok = m.randomize();
        `checkd(ok, 1);
        `checkd(m.q.items[k].x < 10, 1'b1);
        `checkd(m.d.items[k].x < 10, 1'b1);
        `checkd(m.f.items[k].x < 10, 1'b1);
        ok = g.randomize();
        `checkd(ok, 1);
        `checkd(g.q.items[k].x < 10, 1'b1);
        `checkd(g.d.items[k].x < 10, 1'b1);
        `checkd(g.f.items[k].x < 10, 1'b1);
        `checkd(g.q.items[2].x > 200, 1'b1);
        `checkd(g.d.items[2].x > 200, 1'b1);
        `checkd(g.f.items[2].x > 200, 1'b1);
      end
    end
    // Indexed through a state handle
    begin
      automatic CQueue cq = new;
      automatic CDyn cd = new;
      automatic CFixed cf = new;
      automatic GlobalCfg gc = new;
      for (int unsigned k = 0; k < 2; ++k) begin
        cq.cfg.k = k;
        cd.cfg.k = k;
        cf.cfg.k = k;
        gc.q.cfg.k = k;
        gc.d.cfg.k = k;
        gc.f.cfg.k = k;
        repeat (4) begin
          ok = cq.randomize();
          `checkd(ok, 1);
          `checkd(cq.items[k].x, 8'd7);
          ok = cd.randomize();
          `checkd(ok, 1);
          `checkd(cd.items[k].x, 8'd8);
          ok = cf.randomize();
          `checkd(ok, 1);
          `checkd(cf.items[k ^ 1].x, 8'd9);
          ok = gc.randomize();
          `checkd(ok, 1);
          `checkd(gc.q.items[k].x, 8'd7);
          `checkd(gc.d.items[k].x, 8'd8);
          `checkd(gc.f.items[k ^ 1].x, 8'd9);
          `checkd(gc.q.items[2].x > 200, 1'b1);
          `checkd(gc.d.items[2].x > 200, 1'b1);
          `checkd(gc.f.items[2].x > 200, 1'b1);
        end
      end
    end
    // Indexed through a rand handle
    begin
      automatic RQueue rq = new;
      automatic RFixed rf = new;
      for (int unsigned k = 0; k < 3; ++k) begin
        rq.rc.k = k;
        rf.rc.k = k;
        ok = rq.randomize();
        `checkd(ok, 1);
        `checkd(rq.rc.k, k);
        `checkd(rq.items[k].x, 8'd6);
        ok = rf.randomize();
        `checkd(ok, 1);
        `checkd(rf.rc.k, k);
        `checkd(rf.items[k].x, 8'd5);
      end
    end
    // Indexed through an element of a state handle array
    begin
      automatic AQueue aq = new;
      for (int unsigned k = 0; k < 3; ++k) begin
        aq.cfgs[1].k = k;
        ok = aq.randomize();
        `checkd(ok, 1);
        `checkd(aq.items[k].x, 8'd4);
      end
    end
    // Selected by a state member in constraints cloned with a size another class constrains
    begin
      automatic SizedHolder sh = new;
      repeat (10) begin
        sh.f.st.delete();
        repeat (4) begin
          automatic Last e = new;
          sh.f.st.push_back(e);
        end
        ok = sh.randomize();
        `checkd(ok, 1);
        `checkd(sh.f.st.size(), sh.n);
        foreach (sh.f.st[i]) `checkd(sh.f.st[i].b, i == sh.f.st.size() - 1);
        `checkd(sh.f.st[0].b, sh.f.st.size() == 1);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
