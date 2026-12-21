// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An array of rand objects referenced by the constraints of its container: the objects'
// own constraints are solved together with the container's (IEEE 1800-2023 18.5.8), for
// the objects the array holds at each randomize(), for fixed-size and dynamic arrays and
// queues

class ItemBase;
  rand bit [14:0] u;
  rand bit [6:0] p;
  constraint c_u {u < lim();}
  constraint c_p {p < 7'd10;}  // Overridden
  function bit [14:0] lim();
    return 15'd1000;
  endfunction
endclass

class Cfg;
  bit [6:0] max = 7'd110;
endclass

class Sub;
  rand bit [4:0] x;
  // Also an element constraint on a member object, when cloned into Item
  /* verilator lint_off CONSTRAINTIGN */
  constraint c_x {x != 5'd3;}
  /* verilator lint_on CONSTRAINTIGN */
endclass

class Item extends ItemBase;
  rand bit [6:0] v;
  rand Sub s;
  rand bit [3:0] arr[3];
  bit [6:0] odds[$];  // Not rand
  bit [6:0] bad[$] = '{7'd17, 7'd19, 7'd21};  // Not rand
  Cfg cfg = new;  // Not rand
  constraint c_odd {v inside {odds};}
  constraint c_cfg {v < cfg.max;}
  constraint c_bad {foreach (bad[i]) v != bad[i];}
  constraint c_empty {}
  constraint c_p {p < 7'd100;}
  constraint c_forms {
    v dist {[0 : 63] := 1, [64 : 127] := 1};
    unique {v, p};
    solve v before p;
  }
  // Not solved with the container's constraints: the array and the object are not
  // variables of its solver
  /* verilator lint_off CONSTRAINTIGN */
  constraint c_arr {foreach (arr[i]) arr[i] < 4'd3;}
  constraint c_sub {s.x < 5'd4;}
  /* verilator lint_on CONSTRAINTIGN */
  function new();
    s = new;
    for (int i = 1; i < 128; i += 2) odds.push_back(7'(i));
  endfunction
endclass

class Dyn;
  rand Item a[];
  rand bit [6:0] w;
  constraint c_g {
    foreach (a[i]) a[i].v > 7'd16;
    w == a[0].v;
  }
  function new(int n);
    a = new[n];
    foreach (a[i]) a[i] = new;
  endfunction
endclass

class Que;
  rand Item q[$];
  constraint c_g {foreach (q[i]) q[i].v < 7'd40;}
endclass

// Reallocates the array before each randomize()
class Realloc extends Dyn;
  int n;
  function new();
    super.new(1);
  endfunction
  function void pre_randomize();
    a = new[n];
    foreach (a[i]) a[i] = new;
  endfunction
endclass

// Array declared in the base class, constrained in two derived ones
class ArrBase;
  rand Item a[];
endclass

class ArrDerived extends ArrBase;
  constraint c_d {foreach (a[i]) a[i].v != 7'd17;}
endclass

class ArrDerived2 extends ArrBase;
  constraint c_d2 {foreach (a[i]) a[i].v != 7'd19;}
endclass

// Fixed-size arrays: constant index, foreach, ranges not starting at 0
class Fixed;
  rand Item a[2];
  rand Item b[1:2];
  rand Item c[3:1];
  constraint c_g {
    a[1].v > 7'd16;
    foreach (b[i]) b[i].v > 7'd16;
    c[1].v > 7'd16;
  }
  function new();
    foreach (a[i]) a[i] = new;
    foreach (b[i]) b[i] = new;
    foreach (c[i]) c[i] = new;
  endfunction
endclass

// Multi-dimensional arrays, with a null element
class Multi;
  rand Item m[2][3:1];
  rand Item q[$][2];
  constraint c_g {
    m[1][1].v > 7'd16;
    foreach (q[i, j]) q[i][j].v > 7'd16;
  }
  function new();
    Item pair[2];
    foreach (m[i, j]) m[i][j] = new;
    m[0][2] = null;
    repeat (2) begin
      foreach (pair[i]) pair[i] = new;
      q.push_back(pair);
    end
  endfunction
endclass

// Null elements have no object, so no constraints
class Partial;
  rand Item a[3];
  rand Item d[];
  constraint c_g {
    a[0].v > 7'd16;
    d[0].v > 7'd16;
  }
  function new();
    a[0] = new;
    a[2] = new;
    d = new[3];
    d[0] = new;
    d[2] = new;
  endfunction
endclass

// Over 16 objects: the element index in the solver names is not padded
class Big;
  rand Sub s[17];
  constraint c_g {
    s[1].x == 5'd7;
    s[16].x == 5'd9;
  }
  function new();
    foreach (s[i]) s[i] = new;
  endfunction
endclass

// Below an if, an implication or a foreach whose condition or header reads no such member, or
// a foreach over a fixed-size one, only the items on one are ignored
// verilator lint_off CONSTRAINTIGN
class NestedItems;
  rand bit [6:0] v;
  rand bit [6:0] w;
  rand bit [6:0] arr[2];
  rand bit [6:0] m2[2][2];
  constraint ec {
    if (v > 7'd2) {
      w != 7'd3;
      arr[1] == 7'd1;
    }
    v < 7'd10 -> {
      w < 7'd50;
      arr[0] == 7'd2;
    }
    if (v == 7'd99) {arr[0] == 7'd1;}
    else {
      w > 7'd4;
    }
    foreach (arr[i]) arr[i] < 7'd100;
    if (arr[0] > 7'd5) {w == 7'd7;}
    foreach (arr[i]) {
      w != 7'd10 + 7'(i);
      arr[i] < 7'd90;
    }
    foreach (m2[i, j]) v != 7'd4 + 7'(i + j);
  }
endclass
// verilator lint_on CONSTRAINTIGN

class NestedHolder;
  rand NestedItems ns[];
  constraint c_g {foreach (ns[i]) ns[i].v inside {[3 : 9]};}
endclass

// Scalar fields through member objects of the objects, one and two levels down, under hard
// and soft constraints of the container, with the member objects' own constraints
class Leaf;
  rand bit [7:0] g;
  constraint c_g {g < 8'd20;}
endclass

class Init;
  rand bit [7:0] profile;
  rand Leaf glb;
  rand Leaf core[2];
  constraint c_init {profile < 8'd4;}
  constraint c_pair {profile != glb.g;}  // Two member objects of the element
  function new();
    glb = new;
    foreach (core[k]) core[k] = new;
  endfunction
endclass

class Inst;
  rand Init init;
  function new();
    init = new;
  endfunction
endclass

class SoftEnv;
  rand bit [7:0] profile;
  rand Inst inst[];
  constraint c_profile {
    foreach (inst[i]) {
      soft inst[i].init.profile == profile;
      soft inst[i].init.glb.g == 8'd30;
    }
  }
  function new();
    inst = new[2];
    foreach (inst[i]) inst[i] = new;
  endfunction
endclass

class HardEnv;
  rand Inst inst[2];
  constraint c_glb {
    foreach (inst[i]) {
      inst[i].init.glb.g > 8'd10;
      inst[i].init.core[0].g == 8'd5;
      inst[i].init.profile != 8'd2;
    }
  }
  function new();
    foreach (inst[i]) inst[i] = new;
  endfunction
endclass

// A null member object, kept out by a guard
class NullEnv;
  rand Inst q[$];
  constraint c {
    foreach (q[i]) {
      if (q[i].init != null) {
        q[i].init.profile > 8'd1;
        q[i].init.glb.g != 8'd1;
      }
    }
  }
  function new();
    Inst e;
    repeat (2) begin
      e = new;
      q.push_back(e);
    end
    q[1].init = null;
  endfunction
endclass

// Of arrays of more dimensions, of fixed size, dynamic or a queue of them, also with the
// objects' own constraints on their member objects
class InstOwn extends Inst;
  constraint c_own {init.glb.g == init.profile + 8'd10;}
endclass

typedef Inst inst_row_t[1:2];

class GridEnv;
  rand Inst grid[2][3:1];
  rand inst_row_t tq[$];
  rand Inst dq[$][2];
  rand Inst dyn[][2];
  rand Inst cube[2][3:1][0:3];
  rand InstOwn own[1:3][2];
  constraint c_grid {
    foreach (grid[i, j]) {
      grid[i][j].init.glb.g > 8'd10;
      grid[i][j].init.profile != 8'd2;
    }
    foreach (dq[i, j]) dq[i][j].init.glb.g > 8'd10;
    foreach (tq[i, j]) tq[i][j].init.glb.g > 8'd10;
    foreach (dyn[i, j]) dyn[i][j].init.core[1].g == 8'd7;
    foreach (cube[i, j, k]) soft cube[i][j][k].init.profile == 8'd30;
    foreach (own[i, j]) own[i][j].init.profile != 8'd2;
  }
  function new();
    Inst row[2];
    foreach (grid[i, j]) grid[i][j] = new;
    repeat (2) begin
      foreach (row[j]) row[j] = new;
      dq.push_back(row);
      begin
        inst_row_t trow;
        foreach (trow[j]) trow[j] = new;
        tq.push_back(trow);
      end
    end
    dyn = new[3];
    foreach (dyn[i, j]) dyn[i][j] = new;
    foreach (cube[i, j, k]) cube[i][j][k] = new;
    foreach (own[i, j]) own[i][j] = new;
  endfunction
endclass

// Of an array of more dimensions of a member object
class GridOwner;
  rand GridEnv env;
  constraint c_env {foreach (env.grid[i, j]) env.grid[i][j].init.glb.g > 8'd12;}
  function new();
    env = new;
  endfunction
endclass

// Of an array of more dimensions read only by an inline constraint
class GridInline;
  rand Inst il[$][1:2];
  function new();
    Inst row[1:2];
    foreach (row[j]) row[j] = new;
    il.push_back(row);
  endfunction
endclass

// Through a rand handle, not an array
class SingleEnv;
  rand Inst h;
  constraint c {soft h.init.profile == 8'd200;}
  function new();
    h = new;
  endfunction
endclass

// Member objects of a class with a derived class overriding its constraint
class Mode;
  rand bit [7:0] profile;
  constraint c_init {profile < 8'd4;}
endclass

class ModeD extends Mode;
  constraint c_init {profile inside {[8'd6 : 8'd8]};}
endclass

class ModeInst;
  rand Mode m;
endclass

class ModeEnv;
  rand ModeInst a[2];
  constraint c {foreach (a[i]) if (a[i].m != null) a[i].m.profile > 8'd1;}
  function new();
    ModeD d;
    foreach (a[i]) a[i] = new;
    a[0].m = new;
    d = new;
    a[1].m = d;
  endfunction
endclass

module t;
  task automatic check_items(Item items[$], int above, int below);
    foreach (items[i]) begin
      `checkd(items[i].v[0], 1'b1);
      `checkd(items[i].v < 7'd110, 1'b1);
      `checkd(items[i].v inside {7'd17, 7'd19, 7'd21}, 1'b0);
      `checkd(int'(items[i].v) > above, 1'b1);
      `checkd(int'(items[i].v) < below, 1'b1);
      `checkd(items[i].u < 15'd1000, 1'b1);
      `checkd(items[i].p < 7'd100, 1'b1);
      `checkd(items[i].p != items[i].v, 1'b1);
    end
  endtask

  task automatic test_nested_items;
    NestedHolder h = new;
    int randomize_result;
    h.ns = new[3];
    foreach (h.ns[i]) h.ns[i] = new;
    repeat (20) begin
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      foreach (h.ns[i]) `checkd(h.ns[i].w != 7'd3 && h.ns[i].w < 7'd50 && h.ns[i].w > 7'd4, 1'b1);
      foreach (h.ns[i]) `checkd(h.ns[i].w != 7'd10 && h.ns[i].w != 7'd11, 1'b1);
      foreach (h.ns[i]) `checkd(h.ns[i].v inside {7'd3, [7'd7 : 7'd9]}, 1'b1);
    end
  endtask

  task automatic test_dyn;
    Dyn d = new(3);
    int randomize_result;
    int overridden = 0;
    repeat (20) begin
      randomize_result = d.randomize();
      `checkd(randomize_result, 1);
      check_items(d.a, 16, 128);
      `checkd(d.w, d.a[0].v);
      if (d.a[0].p >= 7'd10) ++overridden;
    end
    `checkd(overridden > 0, 1'b1);
    // randomize() with, first on a new object: the objects' constraints still apply
    d = new(2);
    repeat (20) begin
      randomize_result = d.randomize() with {a[1].v < 7'd24;};
      `checkd(randomize_result, 1);
      check_items(d.a, 16, 128);
      `checkd(d.a[1].v < 7'd24, 1'b1);
    end
  endtask

  task automatic test_queue;
    Que qu = new;
    int randomize_result;
    for (int n = 0; n < 4; ++n) begin
      Item it = new;
      // Also randomized on its own, with the constraints of its member object
      randomize_result = it.randomize();
      `checkd(randomize_result, 1);
      `checkd(it.v[0], 1'b1);
      `checkd(it.s.x != 5'd3, 1'b1);
      qu.q.push_back(it);
      repeat (5) begin
        randomize_result = qu.randomize();
        `checkd(randomize_result, 1);
        `checkd(qu.q.size(), n + 1);
        check_items(qu.q, 0, 40);
      end
    end
  endtask

  task automatic test_realloc;
    Realloc r = new;
    int randomize_result;
    for (int n = 1; n < 6; ++n) begin
      r.n = (n * 3) % 5 + 1;  // Grows and shrinks
      randomize_result = r.randomize();
      `checkd(randomize_result, 1);
      `checkd(r.a.size(), (n * 3) % 5 + 1);
      check_items(r.a, 16, 128);
    end
  endtask

  task automatic test_removed;
    // Objects removed from or replaced in the array are left alone
    Dyn d = new(4);
    Item removed;
    Item replaced;
    int randomize_result;
    randomize_result = d.randomize();
    `checkd(randomize_result, 1);
    removed = d.a[3];
    replaced = d.a[1];
    removed.v = 7'd2;
    replaced.v = 7'd4;
    d.a = new[3] (d.a);
    d.a[1] = new;
    repeat (10) begin
      randomize_result = d.randomize();
      `checkd(randomize_result, 1);
      check_items(d.a, 16, 128);
      `checkd(removed.v, 7'd2);
      `checkd(replaced.v, 7'd4);
    end
  endtask

  task automatic test_inherited;
    ArrDerived ad = new;
    ArrDerived2 ad2 = new;
    int randomize_result;
    ad.a = new[2];
    foreach (ad.a[i]) ad.a[i] = new;
    ad2.a = new[2];
    foreach (ad2.a[i]) ad2.a[i] = new;
    repeat (20) begin
      randomize_result = ad.randomize();
      `checkd(randomize_result, 1);
      check_items(ad.a, 0, 128);
      `checkd(ad.a[0].v != 7'd17, 1'b1);
      randomize_result = ad2.randomize();
      `checkd(randomize_result, 1);
      check_items(ad2.a, 0, 128);
      `checkd(ad2.a[0].v != 7'd19, 1'b1);
    end
  endtask

  task automatic test_fixed;
    Fixed f = new;
    int randomize_result;
    repeat (10) begin
      randomize_result = f.randomize();
      `checkd(randomize_result, 1);
      check_items('{f.a[0], f.c[2], f.c[3]}, 0, 128);
      check_items('{f.a[1], f.b[1], f.b[2], f.c[1]}, 16, 128);
    end
  endtask

  task automatic test_multi;
    Multi mu = new;
    int randomize_result;
    repeat (10) begin
      randomize_result = mu.randomize();
      `checkd(randomize_result, 1);
      check_items('{mu.m[1][1], mu.q[0][0], mu.q[0][1], mu.q[1][0], mu.q[1][1]}, 16, 128);
      check_items('{mu.m[0][1], mu.m[0][3], mu.m[1][2], mu.m[1][3]}, 0, 128);
    end
  endtask

  task automatic test_partial;
    Partial pa = new;
    int randomize_result;
    repeat (5) begin
      randomize_result = pa.randomize();
      `checkd(randomize_result, 1);
      check_items('{pa.a[0], pa.d[0]}, 16, 128);
      check_items('{pa.a[2], pa.d[2]}, 0, 128);
    end
  endtask

  task automatic test_big;
    Big b = new;
    int randomize_result;
    randomize_result = b.randomize();
    `checkd(randomize_result, 1);
    `checkd(b.s[1].x, 5'd7);
    `checkd(b.s[16].x, 5'd9);
  endtask

  task automatic test_member_scalars;
    SoftEnv se = new;
    HardEnv he = new;
    NullEnv ne = new;
    SingleEnv sge = new;
    ModeEnv me = new;
    GridEnv ge = new;
    int randomize_result;
    bit profiles[bit [7:0]];
    repeat (20) begin
      randomize_result = se.randomize();
      `checkd(randomize_result, 1);
      foreach (se.inst[i]) begin
        `checkd(se.inst[i].init.profile < 8'd4, 1'b1);
        `checkd(se.inst[i].init.glb.g < 8'd20, 1'b1);
      end
      profiles[se.inst[0].init.profile] = 1;
      randomize_result = he.randomize();
      `checkd(randomize_result, 1);
      foreach (he.inst[i]) begin
        `checkd(he.inst[i].init.glb.g > 8'd10 && he.inst[i].init.glb.g < 8'd20, 1'b1);
        `checkd(he.inst[i].init.core[0].g, 5);
        `checkd(he.inst[i].init.profile inside {0, 1, 3}, 1'b1);
      end
      randomize_result = ne.randomize();
      `checkd(randomize_result, 1);
      `checkd(ne.q[0].init.profile inside {[8'd2 : 8'd3]}, 1'b1);
      randomize_result = sge.randomize();
      `checkd(randomize_result, 1);
      `checkd(sge.h.init.profile < 8'd4, 1'b1);
      randomize_result = me.randomize();
      `checkd(randomize_result, 1);
      `checkd(me.a[0].m.profile inside {[8'd2 : 8'd3]}, 1'b1);
      `checkd(me.a[1].m.profile inside {[8'd6 : 8'd8]}, 1'b1);
      randomize_result = ge.randomize();
      `checkd(randomize_result, 1);
      foreach (ge.grid[i, j]) begin
        `checkd(ge.grid[i][j].init.glb.g > 8'd10 && ge.grid[i][j].init.glb.g < 8'd20, 1'b1);
        `checkd(ge.grid[i][j].init.profile inside {0, 1, 3}, 1'b1);
      end
      foreach (ge.dq[i, j]) begin
        `checkd(ge.dq[i][j].init.glb.g > 8'd10 && ge.dq[i][j].init.glb.g < 8'd20, 1'b1);
      end
      foreach (ge.tq[i, j]) begin
        `checkd(ge.tq[i][j].init.glb.g > 8'd10 && ge.tq[i][j].init.glb.g < 8'd20, 1'b1);
      end
      begin
        automatic GridOwner go = new;
        automatic GridInline gi = new;
        randomize_result = go.randomize();
        `checkd(randomize_result, 1);
        foreach (go.env.grid[i, j]) begin
          `checkd(go.env.grid[i][j].init.glb.g > 8'd12 && go.env.grid[i][j].init.glb.g < 8'd20,
                  1'b1);
        end
        randomize_result = gi.randomize() with {
          foreach (il[i, j]) il[i][j].init.glb.g > 8'd10;
        };
        `checkd(randomize_result, 1);
        foreach (gi.il[i, j]) begin
          `checkd(gi.il[i][j].init.glb.g > 8'd10 && gi.il[i][j].init.glb.g < 8'd20, 1'b1);
        end
      end
      foreach (ge.dyn[i, j]) begin
        `checkd(ge.dyn[i][j].init.core[1].g, 7);
        `checkd(ge.dyn[i][j].init.profile < 8'd4, 1'b1);
        `checkd(ge.dyn[i][j].init.glb.g < 8'd20, 1'b1);
        `checkd(ge.dyn[i][j].init.profile != ge.dyn[i][j].init.glb.g, 1'b1);
      end
      foreach (ge.cube[i, j, k]) begin
        `checkd(ge.cube[i][j][k].init.profile < 8'd4, 1'b1);
        `checkd(ge.cube[i][j][k].init.profile != ge.cube[i][j][k].init.glb.g, 1'b1);
      end
      foreach (ge.own[i, j]) begin
        `checkd(ge.own[i][j].init.profile inside {0, 1, 3}, 1'b1);
        `checkd(ge.own[i][j].init.glb.g, ge.own[i][j].init.profile + 8'd10);
      end
    end
    `checkd(profiles.num() > 1, 1'b1);
  endtask

  initial begin
    test_member_scalars();
    test_nested_items();
    test_fixed();
    test_multi();
    test_partial();
    test_big();
    test_dyn();
    test_queue();
    test_realloc();
    test_removed();
    test_inherited();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
