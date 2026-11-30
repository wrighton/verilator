// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The objects of a rand handle array that their own randomize() randomizes solve the constraints
// of their rand object members, also where their class is randomized only that way

class Item;
  rand bit [7:0] x;
  bit bad;
  constraint c_x {x < 8'd5;}
  constraint c_bad {bad -> x > 8'd10;}
endclass

class Holding;
  rand bit [7:0] y;
  rand Item c;
  function new();
    c = new;
  endfunction
endclass

// With constraints of its own
class HoldingCon;
  rand bit [7:0] y;
  rand Item c;
  constraint c_y {y < 8'd100;}
  function new();
    c = new;
  endfunction
endclass

// Also randomized directly
class Direct;
  rand bit [7:0] y;
  rand Item c;
  function new();
    c = new;
  endfunction
endclass

class InQueue;
  rand Holding h[$];
  rand bit [7:0] u;
  function new();
    Holding hd;
    repeat (2) begin
      hd = new;
      h.push_back(hd);
    end
  endfunction
endclass

class InDyn;
  rand Holding h[];
  rand HoldingCon hc[];
  rand bit [7:0] u;
  constraint c_u {u < 8'd50;}
  function new();
    h = new[2];
    foreach (h[i]) h[i] = new;
    hc = new[2];
    foreach (hc[i]) hc[i] = new;
  endfunction
endclass

class InFixed;
  rand Holding h[2];
  rand Direct dh[2];
  function new();
    foreach (h[i]) h[i] = new;
    foreach (dh[i]) dh[i] = new;
  endfunction
endclass

// Its constraints read the objects, which it solves
class Owner;
  rand Holding h[2];
  constraint c_y {foreach (h[i]) h[i].y < 8'd50;}
  function new();
    foreach (h[i]) h[i] = new;
  endfunction
endclass

// A guarded read of a rand object member of the objects, null or not: there is no object
// through a null handle, so none of its constraints apply (IEEE 1800-2023 18.5.8)
class Small;
  rand bit [3:0] v;
  rand bit y;
  constraint c_v {v inside {[1:5]};}
  constraint c_y {
    solve y before v;
    y -> v == 4'd1;
  }
endclass

// Derived, with no constraints of its own
class SmallD extends Small;
endclass

class Guarded;
  rand bit [3:0] p;
  rand bit [3:0] x;
  rand Small s;
  bit [3:0] lim;
  constraint c_p {p <= lim;}
  constraint c_x {x > 4'd8;}
  constraint c_s {if (s != null) x == s.v + 4'd8;}
endclass

class InGuarded;
  rand Guarded g[2];
  function new();
    foreach (g[i]) g[i] = new;
    g[0].lim = 15;
    g[1].lim = 3;
  endfunction
endclass

// Of a class with a derived class declaring constraints, of which the object may be: its
// constraints are not solved, as before
class Leaf;
  rand bit [3:0] v;
  constraint c_v {v inside {[1:5]};}
endclass

class BigLeaf extends Leaf;
  constraint c_v {v inside {[10:15]};}
endclass

class GuardedLeaf;
  rand bit [3:0] p;
  rand Leaf l;
  constraint c_l {if (l != null) p == l.v;}
endclass

// Whose constraints read the size of an array, which the solve here does not give: not
// solved by the objects, as before
class SizedLeaf;
  rand bit [3:0] v;
  rand bit [3:0] d[];
  constraint c_d {d.size() == 2;}
endclass

class GuardedSized;
  rand bit [3:0] p;
  rand SizedLeaf z;
  constraint c_z {if (z != null) p == z.v;}
endclass

class InGuardedSized;
  rand GuardedSized g[2];
  function new();
    foreach (g[i]) g[i] = new;
  endfunction
endclass

class InGuardedLeaf;
  rand GuardedLeaf g[2];
  function new();
    foreach (g[i]) g[i] = new;
  endfunction
endclass

module t;
  task automatic check_guarded(InGuarded ig);
    int randomize_result;
    repeat (8) begin
      randomize_result = ig.randomize();
      `checkd(randomize_result, 1);
      `checkd(ig.g[1].p <= 3, 1'b1);
      foreach (ig.g[i]) begin
        `checkd(ig.g[i].x > 8, 1'b1);
        if (ig.g[i].s != null) begin
          `checkd(ig.g[i].s.v >= 1 && ig.g[i].s.v <= 5, 1'b1);
          if (ig.g[i].s.y) `checkd(ig.g[i].s.v, 1);
          `checkd(ig.g[i].x, ig.g[i].s.v + 8);
        end
      end
    end
  endtask

  task automatic check_guarded_leaf(InGuardedLeaf gl);
    int randomize_result;
    repeat (8) begin
      randomize_result = gl.randomize();
      `checkd(randomize_result, 1);
      foreach (gl.g[i]) if (gl.g[i].l != null) `checkd(gl.g[i].p, gl.g[i].l.v);
    end
  endtask

  task automatic check_guarded_sized(InGuardedSized gs);
    int randomize_result;
    repeat (4) begin
      randomize_result = gs.randomize();
      `checkd(randomize_result, 1);
      foreach (gs.g[i]) if (gs.g[i].z != null) `checkd(gs.g[i].p, gs.g[i].z.v);
    end
  endtask

  task automatic check_items(Holding h[$], ref int changes, ref bit [7:0] last);
    foreach (h[i]) `checkd(h[i].c.x < 5, 1'b1);
    changes += (h[0].c.x != last);
    last = h[0].c.x;
  endtask

  initial begin
    automatic InQueue q = new;
    automatic InDyn d = new;
    automatic InFixed f = new;
    automatic Owner o = new;
    automatic Direct direct = new;
    automatic InGuarded ig = new;
    automatic InGuarded igd = new;
    automatic InGuardedLeaf gl = new;
    automatic BigLeaf big = new;
    automatic SmallD smallD = new;
    automatic InGuardedSized gs = new;
    int randomize_result;
    int qc, dc, fc, oc, hcc;
    bit [7:0] ql, dl, fl, ol, hcl;

    qc = 0;
    dc = 0;
    fc = 0;
    oc = 0;
    hcc = 0;

    randomize_result = direct.randomize();
    `checkd(randomize_result, 1);
    `checkd(direct.c.x < 5, 1'b1);
    repeat (16) begin
      randomize_result = q.randomize();
      `checkd(randomize_result, 1);
      check_items(q.h, qc, ql);
      randomize_result = d.randomize();
      `checkd(randomize_result, 1);
      `checkd(d.u < 50, 1'b1);
      check_items(d.h, dc, dl);
      foreach (d.hc[i]) begin
        `checkd(d.hc[i].y < 100, 1'b1);
        `checkd(d.hc[i].c.x < 5, 1'b1);
      end
      hcc += (d.hc[0].c.x != hcl);
      hcl = d.hc[0].c.x;
      randomize_result = f.randomize();
      `checkd(randomize_result, 1);
      check_items(f.h, fc, fl);
      foreach (f.dh[i]) `checkd(f.dh[i].c.x < 5, 1'b1);
      randomize_result = o.randomize();
      `checkd(randomize_result, 1);
      foreach (o.h[i]) `checkd(o.h[i].y < 50, 1'b1);
      check_items(o.h, oc, ol);
    end
    `checkd(qc > 4, 1'b1);
    `checkd(dc > 4, 1'b1);
    `checkd(fc > 4, 1'b1);
    `checkd(oc > 4, 1'b1);
    `checkd(hcc > 4, 1'b1);

    // An infeasible constraint of a member object fails the call
    q.h[1].c.bad = 1;
    randomize_result = q.randomize();
    `checkd(randomize_result, 0);
    d.h[0].c.bad = 1;
    randomize_result = d.randomize();
    `checkd(randomize_result, 0);
    d.h[0].c.bad = 0;
    d.hc[1].c.bad = 1;
    randomize_result = d.randomize();
    `checkd(randomize_result, 0);
    f.h[1].c.bad = 1;
    randomize_result = f.randomize();
    `checkd(randomize_result, 0);
    f.h[1].c.bad = 0;
    f.dh[0].c.bad = 1;
    randomize_result = f.randomize();
    `checkd(randomize_result, 0);
    o.h[0].c.bad = 1;
    randomize_result = o.randomize();
    `checkd(randomize_result, 0);

    // Members null, one set, all set
    check_guarded(ig);
    ig.g[0].s = new;
    check_guarded(ig);
    ig.g[1].s = new;
    check_guarded(ig);
    // An object of a derived class with no constraints of its own
    igd.g[0].s = smallD;
    igd.g[1].s = new;
    check_guarded(igd);
    check_guarded_sized(gs);
    gs.g[0].z = new;
    check_guarded_sized(gs);
    check_guarded_leaf(gl);
    gl.g[0].l = big;
    gl.g[1].l = new;
    check_guarded_leaf(gl);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
