// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0


// verilog_format: off
`define check_rand(cl, field, cond) \
begin \
   automatic longint prev_result; \
   automatic int ok = 0; \
   if (!bit'(cl.randomize())) $stop; \
   prev_result = longint'(field); \
   if (!(cond)) $stop; \
   repeat(20) begin \
      longint result; \
      if (!bit'(cl.randomize())) $stop; \
      result = longint'(field); \
      if (!(cond)) $stop; \
      if (result != prev_result) ok = 1; \
      prev_result = result; \
   end \
   if (ok != 1) $stop; \
end
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Base;
  typedef struct {
    rand bit [6:0] lo;
    rand bit [8:0] hi;
  } pair_t;

  rand bit [1:0] x;
  rand bit [1:0] y;
  rand pair_t pair;
  rand bit [6:0] fixed_arr[3];
  rand pair_t pair_fixed_arr[3];
  rand int queue[$];
  rand pair_t pair_queue[$];
  rand int assoc[string];
  rand pair_t pair_assoc[string];
  rand bit [6:0] keyed_arr[2][int];
  rand bit [6:0] uniq_queue[$];
  rand bit [6:0] uniq_dyn[];

  rand static bit [5:0] stat_int;

  function new();
    queue = '{1, 1};
    pair_queue = '{'{default: 0}, '{default: 0}};
    assoc["a"] = 0;
    assoc["b"] = 0;
    pair_assoc["a"] = '{default: 0};
    pair_assoc["b"] = '{default: 0};
  endfunction

  constraint constr1 {
    x != 0;
    stat_int % 5 == 1;
    pair.lo != 0;
    pair.hi != 0;
    foreach (fixed_arr[i]) fixed_arr[i] != 0;
    foreach (pair_fixed_arr[i]) {pair_fixed_arr[i].lo != 0;}
    queue.size() inside {[3 : 5]};
    unique {queue};
    foreach (pair_queue[i]) {pair_queue[i].lo != 0;}
    foreach (assoc[key]) {assoc[key] inside {[50 : 70]};}
    foreach (pair_assoc[key]) {pair_assoc[key].hi != 0;}
    foreach (keyed_arr[i, key]) {keyed_arr[i][key] != 0;}
    unique {uniq_queue};
    unique {uniq_dyn};
  }
endclass

class Derv extends Base;
  rand int z;
  constraint constr2 {
    x != 1;
    y % 2 == 1;
    z == 1;
  }
endclass

class Derv2 extends Derv;
endclass


// A natively sampled array of a copy of an object that solved it
class NativeCopy;
  rand bit [6:0] q[$];
  rand bit [6:0] x;
  constraint c1 {foreach (q[i]) q[i] inside {[10 : 20]};}
  constraint c2 {x < 50;}
endclass

// A natively sampled fixed-size array of a copy of an object that sampled it
class NativeFixedCopy;
  rand bit [6:0] a[3];
  constraint c1 {foreach (a[i]) a[i] inside {[30 : 40]};}
endclass

// Unique arrays grown after the object was randomized, then copied
class GrownCopy;
  rand bit [6:0] q[$];
  rand bit [6:0] d[];
  constraint c1 {
    unique {q};
    unique {d};
  }
endclass

class Goal;
  typedef struct {rand bit [6:0] f;} goal_t;
  rand goal_t s;
  rand bit [6:0] y;
  bit [6:0] goal;
  constraint c_goal {
    s.f == goal;
    y == s.f;
  }
endclass

class GoalArr;
  typedef struct {
    rand bit [6:0] f;
    rand bit [6:0] a[2];
  } mixed_t;
  rand mixed_t sa;
  rand bit [6:0] q[$];
  rand bit [6:0] m[int];
  rand bit [6:0] fa[3];
  rand bit [6:0] da[];
  constraint c_arr {
    foreach (q[i]) q[i] < 7'd10;
    foreach (m[k]) m[k] < 7'd10;
    foreach (fa[i]) fa[i] < 7'd10;
    foreach (da[i]) da[i] < 7'd10;
    sa.f < 7'd10;
    foreach (sa.a[i]) sa.a[i] < 7'd10;
  }
endclass

class ShadowB;
  typedef struct {rand bit [6:0] f;} sh_t;
  rand sh_t s;
  constraint c_b {s.f == 7'd3;}
endclass

class ShadowD extends ShadowB;
  rand sh_t s;
  constraint c_d {s.f < 7'd50;}
endclass

class ShadowArrB;
  typedef struct {rand bit [3:0] f[2];} arr_t;
  rand arr_t s;
  constraint c_b {s.f[0] == 4'd3;}
endclass

class ShadowArrD extends ShadowArrB;
  typedef struct {
    rand bit [3:0] f;
    rand bit [3:0] g;
  } scal_t;
  rand scal_t s;
  constraint c_d {s.g == 4'd5;}
endclass

typedef struct {rand bit [6:0] x;} stat_t;

class StaticB;
  static rand stat_t h;
  constraint c_b {h.x == 7'd3;}
endclass

class StaticD extends StaticB;
  rand stat_t h;
  constraint c_d {h.x < 7'd100;}
endclass

// The copy of the randomizer of an object a 'randomize() with' makes draws the values the
// object's randomizer draws next, not again those it drew
class Dropped;
  rand bit [3:0] v;
  constraint c_soft {soft v == 4'd3;}
  constraint c_off {disable soft v;}
endclass

class Empty;
endclass

class ClsRandC extends Empty;
  randc bit [3:0] x;
endclass

module t;
  Base copied;
  Base base_for_copy;
  Derv derv;
  Derv2 derv2;

  task test;
    `check_rand(copied, copied.x, copied.x > 1 && derv.x == 0);
    `check_rand(copied, copied.stat_int,
                copied.stat_int % 5 == 1 && copied.stat_int == derv.stat_int);
    `check_rand(copied, copied.y, copied.y % 2 == 1 && derv.y == 0);
    `check_rand(copied, copied.pair.lo, copied.pair.lo != 0 && derv.pair.lo == 0);
    `check_rand(copied, copied.fixed_arr[1], copied.fixed_arr[1] != 0 && derv.fixed_arr[1] == 0);
    `check_rand(copied, copied.pair_fixed_arr[2].lo,
                copied.pair_fixed_arr[2].lo != 0 && derv.pair_fixed_arr[2].lo == 0);
    `check_rand(copied, copied.queue.size(),
                copied.queue.size() inside {[3 : 5]} && derv.queue.size() == 2);
    foreach (copied.queue[i]) begin
      foreach (copied.queue[j]) begin
        if (i != j && copied.queue[i] == copied.queue[j]) $stop;
      end
    end
    if (derv.queue[0] != 1 || derv.queue[1] != 1) $stop;
    `check_rand(copied, copied.pair_queue[1].lo,
                copied.pair_queue[1].lo != 0 && derv.pair_queue[1].lo == 0);
    `check_rand(copied, copied.assoc["a"],
                copied.assoc["a"] >= 50 && copied.assoc["a"] <= 70 && derv.assoc["a"] == 0);
    `check_rand(copied, copied.pair_assoc["a"].hi,
                copied.pair_assoc["a"].hi != 0 && derv.pair_assoc["a"].hi == 0);
    // Elements added after new(), before the copy
    `check_rand(copied, copied.assoc["c"],
                copied.assoc["c"] >= 50 && copied.assoc["c"] <= 70 && derv.assoc["c"] == 0);
    `check_rand(copied, copied.pair_assoc["c"].hi,
                copied.pair_assoc["c"].hi != 0 && derv.pair_assoc["c"].hi == 0);
    `check_rand(copied, copied.uniq_queue[1],
                copied.uniq_queue[0] != copied.uniq_queue[1] && derv.uniq_queue[1] == 0);
    `check_rand(copied, copied.uniq_dyn[1],
                copied.uniq_dyn[0] != copied.uniq_dyn[1] && derv.uniq_dyn[1] == 0);
    `check_rand(copied, copied.keyed_arr[1][4],
                copied.keyed_arr[1][4] != 0 && derv.keyed_arr[1][4] == 0);
  endtask

  task add_elements;
    derv.assoc["c"] = 0;
    derv.pair_assoc["c"] = '{default: 0};
    derv.uniq_queue = '{0, 0};
    derv.uniq_dyn = new[2];
    derv.keyed_arr[1][4] = 0;
  endtask

  initial begin
    ClsRandC cr1, cr2;
    Empty empty1, empty2;
    Goal src, cp;
    GoalArr asrc, acp;
    ShadowD sd, sd2;
    ShadowB sb;
    ShadowArrD sad, sad2;
    ShadowArrB sab;
    StaticD td, td2;
    bit [15:0] visited;

    derv = new;
    add_elements();
    base_for_copy = derv;
    copied = new base_for_copy;
    test();

    derv2 = new;
    derv = derv2;
    add_elements();
    base_for_copy = derv;
    copied = new base_for_copy;
    test();

    if (derv.z != 0) $stop;
    $cast(derv, copied);
    void'(derv.randomize());
    if (derv.z != 1) $stop;

    begin
      automatic NativeCopy native_orig = new;
      automatic NativeCopy native_copy;
      native_orig.q = '{0, 0, 0};
      native_orig.c1.constraint_mode(0);
      if (!bit'(native_orig.randomize())) $stop;
      native_orig.q = '{0, 0, 0};
      native_copy = new native_orig;
      native_copy.c1.constraint_mode(1);
      if (!bit'(native_copy.randomize())) $stop;
      foreach (native_copy.q[i]) if (!(native_copy.q[i] inside {[10 : 20]})) $stop;
      if (native_orig.q != '{0, 0, 0}) $stop;
    end

    begin
      automatic NativeFixedCopy fixed_orig = new;
      automatic NativeFixedCopy fixed_copy;
      if (!bit'(fixed_orig.randomize())) $stop;
      fixed_orig.a = '{0, 0, 0};
      fixed_copy = new fixed_orig;
      if (!bit'(fixed_copy.randomize())) $stop;
      foreach (fixed_copy.a[i]) if (!(fixed_copy.a[i] inside {[30 : 40]})) $stop;
      fixed_copy.c1.constraint_mode(0);
      if (!bit'(fixed_copy.randomize())) $stop;
      if (fixed_orig.a != '{0, 0, 0}) $stop;
    end

    begin
      automatic GrownCopy grown_orig = new;
      automatic GrownCopy grown_copy;
      grown_orig.q = '{0, 0};
      grown_orig.d = new[2];
      if (!bit'(grown_orig.randomize())) $stop;
      grown_orig.q.push_back(0);
      grown_orig.q.push_back(0);
      grown_orig.d = new[4];
      grown_copy = new grown_orig;
      repeat (3) begin
        if (!bit'(grown_copy.randomize())) $stop;
        foreach (grown_copy.q[i])
          foreach (grown_copy.q[j]) if (i != j && grown_copy.q[i] == grown_copy.q[j]) $stop;
        foreach (grown_copy.d[i])
          foreach (grown_copy.d[j]) if (i != j && grown_copy.d[i] == grown_copy.d[j]) $stop;
      end
      if (grown_orig.q != '{grown_orig.q[0], grown_orig.q[1], 0, 0}) $stop;
      if (grown_orig.d != '{0, 0, 0, 0}) $stop;
    end

    cr1 = new;
    repeat (8) begin
      cr1.randomize();
      visited[cr1.x] = 1;
    end
    empty1 = cr1;
    empty2 = new empty1;
    $cast(cr2, empty2);
    repeat (8) begin
      cr2.randomize();
      if (visited[cr2.x]) $stop;
      visited[cr2.x] = 1;
    end

    src = new;
    src.goal = 11;
    if (src.randomize() != 1) `stop;
    src.y.rand_mode(0);
    cp = new src;
    `checkd(cp.y.rand_mode(), 0);
    cp.y.rand_mode(1);
    cp.goal = 37;
    if (cp.randomize() != 1) `stop;
    `checkd(cp.s.f, 37);
    `checkd(cp.y, 37);
    `checkd(src.s.f, 11);
    `checkd(src.y, 11);
    cp.s.f = 36;
    if (cp.randomize(null) != 0) `stop;
    cp.s.f = 37;
    if (cp.randomize(null) != 1) `stop;
    if (src.randomize(null) != 1) `stop;
    cp.goal = 50;
    if (cp.randomize() with {y > 7'd40;} != 1) `stop;
    `checkd(cp.s.f, 50);
    `checkd(cp.y, 50);
    `checkd(src.s.f, 11);
    `checkd(src.y, 11);
    src = new;
    src.goal = 5;
    cp = new src;
    if (cp.randomize() != 1) `stop;
    `checkd(cp.s.f, 5);
    `checkd(src.s.f, 0);
    asrc = new;
    if (asrc.randomize() != 1) `stop;
    asrc.q.push_back(7'd50);
    asrc.m[3] = 7'd50;
    asrc.fa[2] = 7'd50;
    asrc.da = new[1];
    asrc.da[0] = 7'd50;
    asrc.sa.f = 7'd50;
    asrc.sa.a[1] = 7'd50;
    acp = new asrc;
    `checkd(acp.q.size(), 1);
    `checkd(acp.q[0], 50);
    `checkd(acp.m[3], 50);
    `checkd(acp.fa[2], 50);
    `checkd(acp.da.size(), 1);
    `checkd(acp.da[0], 50);
    if (acp.randomize() != 1) `stop;
    if (acp.q[0] >= 10) `stop;
    if (acp.m[3] >= 10) `stop;
    if (acp.fa[2] >= 10) `stop;
    if (acp.da[0] >= 10) `stop;
    if (acp.sa.f >= 10) `stop;
    if (acp.sa.a[1] >= 10) `stop;
    `checkd(asrc.sa.f, 50);
    `checkd(asrc.sa.a[1], 50);
    `checkd(asrc.q[0], 50);
    `checkd(asrc.m[3], 50);
    `checkd(asrc.fa[2], 50);
    `checkd(asrc.da[0], 50);

    sd = new;
    if (sd.randomize() != 1) `stop;
    sd2 = new sd;
    sb = sd2;
    if (sd2.randomize(null) != 1) `stop;
    `checkd(sb.s.f, 3);
    if (sd2.randomize() != 1) `stop;
    `checkd(sb.s.f, 3);
    if (sd2.s.f >= 50) `stop;
    sad = new;
    if (sad.randomize() != 1) `stop;
    sad2 = new sad;
    sab = sad2;
    sab.s.f[0] = 4'd0;
    if (sad2.randomize() != 1) `stop;
    `checkd(sab.s.f[0], 3);
    `checkd(sad2.s.g, 5);
    td = new;
    if (td.randomize() != 1) `stop;
    td2 = new td;
    StaticB::h.x = 7'd0;
    if (td2.randomize() != 1) `stop;
    `checkd(StaticB::h.x, 3);
    if (td2.h.x >= 100) `stop;

    begin
      automatic Dropped dropped = new;
      automatic bit [15:0] seen = 0;
      repeat (40) if (dropped.randomize() != 1) `stop;
      repeat (16) begin
        if (dropped.randomize() with {disable soft v;} != 1) `stop;
        seen[dropped.v] = 1'b1;
      end
      if ($countones(seen) < 8) `stop;
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
