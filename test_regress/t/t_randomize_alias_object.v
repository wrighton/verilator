// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A member read through a non-rand class handle is a random variable where the object it names
// is randomized, through rand class handles, by the same randomize(), whatever handle names it,
// and state otherwise (IEEE 1800-2023 18.5.8, 18.4)

typedef enum bit [2:0] {
  M0,
  M1,
  M2,
  M3,
  M4
} mode_e;

typedef enum bit [6:0] {
  CA = 3,
  CB = 42,
  CC = 125
} cast_e;

class Tag;
  rand bit [2:0] id;
endclass

class Cell;
  rand bit [3:0] x;
  rand Tag t;
  function new;
    t = new;
  endfunction
endclass

class Item;
  rand bit [1:0] kind;
  rand Cell c;
  function new;
    c = new;
  endfunction
endclass

class SubItem extends Item;
  rand mode_e mode;
  rand bit [2:0] tag;
  bit [3:0] plain;
endclass

// An enum read through a non-rand handle under a cast of its own width, of an object randomized
// through a rand handle of its base class
class CastBase;
  rand bit [1:0] k;
endclass

class CastLeaf extends CastBase;
  rand cast_e a;
endclass

class CastTop;
  rand CastBase r;
  CastLeaf h;
  function new;
    h = new;
    r = h;
  endfunction
  constraint c {
    r.k != 2'd3;
    7'(h.a) != 0;
  }
endclass

// Reached through a globally constrained rand handle of the base class, also members of objects
// it holds
class Reach;
  rand Item r;
  SubItem a;
  constraint c_r {if (r != null) r.kind != 2'd3;}
  constraint c_a {
    a.mode != M0;
    a.tag == 3'd5;
    a.c.x > 4'd10;
    a.plain == 4'd3;
    a.c.t.id != 3'd0;
    if (a.c.t.id == 3'd5) a.c.x == 4'd15;
  }
  function new;
    SubItem d = new;
    r = d;
    a = d;
    a.plain = 4'd3;
  endfunction
endclass

// The same through soft, dist, foreach, solve...before and a dist in a foreach
class Forms;
  rand Item r;
  SubItem a;
  constraint c_r {if (r != null) r.kind != 2'd3;}
  rand bit [2:0] arr[3];
  rand bit [2:0] y;
  constraint c_soft {soft a.mode == M2;}
  constraint c_dist {
    a.tag dist {
      3'd1 := 1,
      3'd2 := 1
    };
  }
  constraint c_each {foreach (arr[i]) arr[i] != a.tag;}
  constraint c_y {y != a.tag;}
  constraint c_order {solve a.tag before y;}
  constraint c_dist_each {
    foreach (arr[i]) {
      a.c.x dist {
        4'd7 := 1,
        4'd8 := 1
      };
    }
  }
  function new;
    SubItem d = new;
    r = d;
    a = d;
  endfunction
endclass

// An alias inside an object reached through a handle, and one of the held object itself
class Path;
  rand Item i;
  SubItem ai;
  constraint c_i {i.kind != 2'd3;}
  constraint c_ri {ai.mode == M1;}
  function new;
    SubItem d = new;
    i = d;
    ai = d;
  endfunction
endclass

class Outer;
  rand Path p;
  rand Item h;
  SubItem ao;
  constraint c_h {h.kind != 2'd3;}
  constraint c_ah {ao.tag == 3'd6;}
  function new;
    SubItem d = new;
    p = new;
    h = d;
    ao = d;
  endfunction
endclass

// Aliases null when randomize() starts, set by its pre_randomize()
class Late;
  rand Item r;
  SubItem a;
  constraint c_r {if (r != null) r.kind != 2'd3;}
  constraint c_a {if (a != null) a.mode == M3;}
  function void pre_randomize();
    if (a == null) begin
      SubItem d = new;
      r = d;
      $cast(a, r);
    end
  endfunction
endclass

// A state object whose methods constraints call
class Flags;
  bit side;
  bit valid;
  bit [2:0] val;
  function bit at_side();
    return side;
  endfunction
  function bit enabled();
    return valid;
  endfunction
  function bit [2:0] value();
    return val;
  endfunction
  function bit [2:0] same(bit [2:0] v);
    return v;
  endfunction
endclass

// Calls of methods of state objects beside reads through non-rand handles: in a guard, in an
// implication, as an operand, nested, in a foreach, and on both objects
class Calls;
  rand Item i;
  rand Item t;
  SubItem ai;
  SubItem at;
  Flags g;
  Flags pi;
  Flags pt;
  rand bit [2:0] arr[2];
  constraint c_r {
    i.kind != 2'd3;
    t.kind != 2'd3;
  }
  constraint c_small {at.c.x < 4'd4;}
  constraint c_guard {if (!g.at_side() && ai.mode == M2) at.c.x >= 4'd2;}
  constraint c_implies {(g.enabled() && at.mode == M1) -> ai.c.x == 4'd9;}
  constraint c_operand {ai.tag != g.value();}
  constraint c_nested {at.tag != g.same(g.value());}
  constraint c_each {foreach (arr[k]) if (g.enabled()) arr[k] != at.tag;}
  constraint c_both {
    if (pi.enabled()) ai.c.t.id == pi.val;
    if (pt.enabled()) at.c.t.id == pt.val;
  }
  function new;
    SubItem d = new;
    SubItem e = new;
    i = d;
    t = e;
    ai = d;
    at = e;
    g = new;
    pi = new;
    pt = new;
  endfunction
endclass

// Three objects read through an array of non-rand handles: 'mode' is not in a state array of
// another object, and 'tag' of all three is in one sum
class RefState;
  mode_e vals[];
  bit off;
endclass

class MultiRef;
  rand Item h0;
  rand Item h1;
  rand Item h2;
  SubItem refs[3];
  RefState rules;
  int offset;
  constraint c_banned {
    rules.off || !(refs[0].mode inside {rules.vals});
    rules.off || !(refs[2].mode inside {rules.vals});
    if (!rules.off) !(refs[1].mode inside {rules.vals});
  }
  constraint c_sum {int'(refs[0].tag) + int'(refs[1].tag) == int'(refs[2].tag) + offset;}
  constraint c_rand {
    h0.c.x < h1.c.x;
    h2.c.x inside {[4'd3 : 4'd12]};
    h2.kind != 2'd0;
  }
  function new;
    rules = new;
    foreach (refs[n]) refs[n] = new;
    h0 = refs[2];
    h1 = refs[0];
    h2 = refs[1];
  endfunction
endclass

// Through an element of an array of non-rand handles at an index of a class member
class Elems;
  rand Item r0;
  rand Item r1;
  SubItem al[2];
  int i = 1;
  constraint c_r {
    r0.kind != 2'd3;
    r1.kind != 2'd3;
  }
  constraint c_sel {al[i].tag != 3'd3;}
  function new;
    SubItem d = new;
    SubItem e = new;
    r0 = d;
    r1 = e;
    al[0] = d;
    al[1] = e;
  endfunction
endclass

// Read only in randomize() with, which also sizes an array, solved first
class Sized;
  rand Item r;
  SubItem a;
  rand bit [3:0] q[];
  constraint c_r {r.kind != 2'd3;}
  constraint c_e {foreach (q[k]) q[k] != 4'd0;}
  function new;
    SubItem d = new;
    r = d;
    a = d;
  endfunction
endclass

// Randomized with arguments, its pre_randomize() randomizing another object, whose reads are
// by their object
class Caller;
  rand bit [3:0] v;
  rand bit [3:0] u;
  Late inner;
  int innerOk;
  function new;
    inner = new;
  endfunction
  function void pre_randomize();
    innerOk = inner.randomize();
  endfunction
endclass

// Members read as state, and a variable to randomize alone
class Holder;
  rand Item r;
  SubItem a;
  constraint c_r {if (r != null) r.kind != 2'd3;}
  rand bit [7:0] v;
  constraint c_v {v < 8'd2 * a.tag + 8'd1;}
  function new;
    SubItem d = new;
    r = d;
    a = d;
  endfunction
endclass

// A merged object's constraint reading, through non-rand handles of an array, by a foreach
// index, and of a queue element, an object its holder randomizes
class Leaf;
  rand bit [2:0] x;
endclass

class Link;
  Leaf l;
endclass

class Part;
  rand bit y;
endclass

class Linked extends Part;
  Link links[2];
  Link lq[$];
  constraint c_l {
    foreach (links[i]) links[i].l.x != 3'd0;
    lq[0].l.x != 3'd7;
  }
endclass

class Top;
  rand Part p;
  rand Leaf r;
  constraint c_t {
    p.y == 1'b1;
    r.x != 3'd1;
  }
  function new;
    Linked d = new;
    Link k = new;
    p = d;
    r = new;
    k.l = r;
    d.links[0] = k;
    d.links[1] = k;
    d.lq.push_back(k);
  endfunction
endclass

// A member's rand_mode turned off by pre_randomize() of the same call, and an object reached
// through a second rand handle when the first is off
class Gate;
  rand Item r0;
  rand Item r1;
  SubItem a;
  bit off;
  constraint c_r {
    r0.kind != 2'd3;
    r1.kind != 2'd3;
  }
  constraint c_a {a.tag != 3'd0;}
  function void pre_randomize;
    a.tag.rand_mode(!off);
  endfunction
  function new;
    SubItem d = new;
    r0 = d;
    r1 = d;
    a = d;
  endfunction
endclass

// Members no constraint names but through a non-rand handle: of the object randomized itself,
// and of an object whose own constraint naming it is off
class Self;
  rand bit [3:0] v;
  Self me;
  constraint c_v {me.v > 4'd9;}
  function new;
    me = this;
  endfunction
endclass

class Moded extends SubItem;
  constraint c_m {mode != M4;}
endclass

class Modes;
  rand Item r;
  Moded a;
  constraint c_r {r.kind != 2'd3;}
  constraint c_a {a.mode inside {M1, M2, M4};}
  function new;
    Moded d = new;
    r = d;
    a = d;
  endfunction
endclass

// Members no constraint of their object names, of an object randomized through a rand handle of
// the base class: a variable of its own, with the values of its enum, kept where its rand_mode is
// off
class Kind;
  rand bit [1:0] k;
endclass

class KindSub extends Kind;
  rand mode_e m;
endclass

class Unnamed;
  rand Kind r;
  KindSub a;
  constraint c_r {r.k != 2'd3;}
  constraint c_a {a.m != M0;}
  function new;
    KindSub d = new;
    r = d;
    a = d;
  endfunction
endclass

class Pairs extends Item;
  rand bit [3:0] b;
  rand bit [3:0] c;
endclass

class Mixmode;
  rand Item r;
  Pairs a;
  constraint c_r {r.kind != 2'd3;}
  constraint c_bc {a.b == a.c;}
  function new;
    Pairs d = new;
    r = d;
    a = d;
  endfunction
endclass

// Bounds of dist ranges, and operands of operators the solver does not have, read through
// handles that are not rand; those of the dists follow the object that the call randomizes
class Bounds;
  rand bit [6:0] low, high;
endclass

class BoundsHolder;
  Bounds bounds;
endclass

class Operands;
  Bounds bounds = new;
  Bounds elements[2];
  BoundsHolder holder = new;
  int index;
  int exponent;
  rand bit [6:0] in_range, from_low, at_element, soft_value, guarded, root, power, scaled;
  rand bit same, low_match;
  rand bit [62:0] wide_power;
  constraint c_range {
    in_range dist {
      [0 : bounds.high] := 1
    };
  }
  constraint c_from {
    from_low dist {
      [bounds.low : bounds.high] :/ 2,
      7'd127 := 1
    };
  }
  constraint c_element {
    at_element dist {
      [elements[index].low : 7'd100] := 1
    };
  }
  constraint c_soft {
    soft soft_value dist {
      [holder.bounds.low : holder.bounds.low + 7'd1] := 1
    };
  }
  constraint c_guarded {
    index == 1 ->
    guarded dist {[0 : bounds.low] := 1};
  }
  constraint c_root {root == 7'($rtoi($sqrt(real'(bounds.high))));}
  constraint c_power {power == 7'(bounds.low ** exponent);}
  constraint c_wide_power {wide_power == 63'h1_0000_0001 ** exponent;}
  constraint c_scaled {scaled < 7'(int'(real'(bounds.high) * 0.5));}
  constraint c_same {same == (bounds.low === 7'd2);}
  constraint c_low_match {
    if (bounds.low ==? 7'b00000?1)
    low_match == 1'b1;
    else
    low_match == 1'b0;
  }
  function new;
    foreach (elements[i]) elements[i] = new;
    holder.bounds = elements[0];
  endfunction
  function void check;
    `checkd(in_range <= bounds.high, 1);
    `checkd((from_low >= bounds.low && from_low <= bounds.high) || from_low == 7'd127, 1);
    `checkd(at_element >= elements[index].low && at_element <= 7'd100, 1);
    `checkd(soft_value inside {elements[0].low, elements[0].low + 7'd1}, 1);
    `checkd(index != 1 || guarded <= bounds.low, 1);
    `checkd(root, 7'($rtoi($sqrt(real'(bounds.high)))));
    `checkd(power, 7'(bounds.low ** exponent));
    `checkd(wide_power, 63'h1_0000_0001 ** exponent);
    `checkd(scaled < 7'(int'(real'(bounds.high) * 0.5)), 1);
    `checkd(same, bounds.low == 7'd2);
    `checkd(low_match, bounds.low[0] && bounds.low < 7'd4);
  endfunction
endclass

// The value of an 'inside' an array is a value also beside a rand handle of the class
class ListedBounds;
  rand Bounds solved = new;
  Bounds bounds = new;
  bit [6:0] lows[$] = '{1, 3};
  rand bit [6:0] in_range;
  constraint c_range {
    in_range dist {
      [0 : (bounds.low inside {lows}) ? 5 : 90] := 1
    };
  }
endclass

class NamedBounds extends Bounds;
  rand bit [6:0] top;
endclass

class OwnedBounds;
  rand Bounds owned;
  NamedBounds bounds = new;
  rand bit [6:0] in_range;
  constraint c_owned {
    owned.low < owned.high;
    owned.high > 7'd3;
  }
  constraint c_range {
    in_range dist {
      [bounds.low : bounds.top] := 1
    };
  }
  function new;
    owned = bounds;
  endfunction
endclass

module t;
  initial begin
    // Of an object randomized through a rand handle of the base class, read through a
    // non-rand handle
    begin
      automatic Reach re = new;
      automatic SubItem other = new;
      automatic SubItem keep;
      automatic int ok;
      automatic int modes_seen;
      automatic int ids;
      automatic int xs;
      automatic int kinds;
      // Reached: random, also through rand handles of the object, guards too, the non-rand member
      // fixed; every value allowed is taken, as 5 of the id that a guard makes rarer too
      modes_seen = 0;
      ids = 0;
      xs = 0;
      for (int n = 0; n < 600; ++n) begin
        ok = re.randomize();
        `checkd(ok, 1);
        `checkd(re.a.mode != M0, 1);
        `checkd(re.a.tag, 3'd5);
        `checkd(re.a.c.x > 4'd10, 1);
        `checkd(re.a.plain, 4'd3);
        `checkd(re.a.c.t.id != 3'd0, 1);
        if (re.a.c.t.id == 3'd5) `checkd(re.a.c.x, 4'd15);
        modes_seen |= 1 << re.a.mode;
        ids |= 1 << re.a.c.t.id;
        xs |= 1 << re.a.c.x;
      end
      `checkd(modes_seen, 'b11110);
      `checkd(ids, 'b11111110);
      `checkd(xs, 'b1111100000000000);

      // The member's rand_mode off: state, the others random
      re.a.mode = M3;
      re.a.mode.rand_mode(0);
      kinds = 0;
      for (int n = 0; n < 200; ++n) begin
        ok = re.randomize();
        `checkd(ok, 1);
        `checkd(re.a.mode, M3);
        kinds |= 1 << re.a.kind;
      end
      `checkd(kinds, 'b111);
      re.a.mode.rand_mode(1);

      // The rand handle's rand_mode off, null, or holding another object: state, each value set
      // so that every constraint holds
      re.a.mode = M2;
      re.a.tag = 3'd5;
      re.a.c.x = 4'd12;
      re.a.c.t.id = 3'd3;
      re.r.rand_mode(0);
      for (int n = 0; n < 20; ++n) begin
        ok = re.randomize();
        `checkd(ok, 1);
        `checkd(re.a.mode, M2);
        `checkd(re.a.c.x, 4'd12);
      end
      re.r.rand_mode(1);
      keep = re.a;
      re.r = null;
      for (int n = 0; n < 20; ++n) begin
        ok = re.randomize();
        `checkd(ok, 1);
        `checkd(re.a.mode, M2);
        `checkd(re.a.c.x, 4'd12);
      end
      other.tag = 3'd5;
      other.c.x = 4'd15;
      other.c.t.id = 3'd2;
      re.r = other;
      for (int n = 0; n < 20; ++n) begin
        ok = re.randomize();
        `checkd(ok, 1);
        `checkd(re.a.mode, M2);
        `checkd(re.a.c.x, 4'd12);
      end

      // Reached on some calls only, and the alias moved between objects
      re.r = keep;
      other.mode = M1;
      other.plain = 4'd3;
      modes_seen = 0;
      for (int n = 0; n < 200; ++n) begin
        re.r = n % 2 != 0 ? null : keep;
        ok = re.randomize();
        `checkd(ok, 1);
        `checkd(re.a.mode != M0, 1);
        if (n % 2 != 0) begin
          `checkd(re.a.mode, keep.mode);
        end
        else begin
          modes_seen |= 1 << re.a.mode;
        end
      end
      `checkd(modes_seen, 'b11110);
      re.r = keep;
      other.tag = 3'd5;
      other.c.x = 4'd15;
      other.c.t.id = 3'd2;
      modes_seen = 0;
      for (int n = 0; n < 200; ++n) begin
        re.a = n % 2 != 0 ? other : keep;
        ok = re.randomize();
        `checkd(ok, 1);
        if (n % 2 != 0) begin
          `checkd(re.a.mode, M1);
        end
        else begin
          modes_seen |= 1 << re.a.mode;
        end
      end
      `checkd(modes_seen, 'b11110);
      re.a = keep;

      // In randomize() with: one and two levels, a guard, a set, a local of the caller named as the
      // member, and the class constraints with them
      begin
        automatic mode_e mode = M2;
        modes_seen = 0;
        ids = 0;
        for (int n = 0; n < 200; ++n) begin
          ok = re.randomize() with {
            a.mode != local:: mode;
            a.mode != mode;
            !(a.mode inside {M0, M3});
            a.c.t.id != 3'd1;
            if (a.c.t.id == 3'd6) a.c.x == 4'd14;
          };
          `checkd(ok, 1);
          `checkd(re.a.mode == M1 || re.a.mode == M4, 1);
          `checkd(re.a.c.t.id > 3'd1, 1);
          `checkd(re.a.c.x > 4'd10, 1);
          if (re.a.c.t.id == 3'd6) `checkd(re.a.c.x, 4'd14);
          modes_seen |= 1 << re.a.mode;
          ids |= 1 << re.a.c.t.id;
        end
        `checkd(modes_seen, 'b10010);
        `checkd(ids, 'b11111100);
      end

      // A fresh object handed, through its handle and its alias, an object it does not randomize
      begin
        automatic Reach fresh = new;
        automatic mode_e mode0 = keep.mode;
        automatic bit [2:0] tag0 = keep.tag;
        automatic bit [3:0] x0 = keep.c.x;
        automatic bit [1:0] kind0 = keep.kind;
        fresh.r = keep;
        fresh.a = keep;
        fresh.r.rand_mode(0);
        for (int n = 0; n < 20; ++n) begin
          ok = fresh.randomize();
          `checkd(ok, 1);
          `checkd(keep.mode, mode0);
          `checkd(keep.tag, tag0);
          `checkd(keep.c.x, x0);
          `checkd(keep.kind, kind0);
        end
      end

      // randomize(null) checks the values
      re.a.mode = M4;
      re.a.tag = 3'd5;
      re.a.c.x = 4'd11;
      re.a.c.t.id = 3'd3;
      ok = re.randomize(null);
      `checkd(ok, 1);
      `checkd(re.a.mode, M4);
    end

    // Set by pre_randomize() of the same call
    begin
      automatic Late la = new;
      automatic int ok;
      automatic int kinds;
      kinds = 0;
      for (int n = 0; n < 50; ++n) begin
        ok = la.randomize();
        `checkd(ok, 1);
        `checkd(la.a.mode, M3);
        kinds |= 1 << la.a.kind;
      end
      `checkd(kinds, 'b111);
    end

    // randomize(v) leaves the object's members state
    begin
      automatic Holder ho = new;
      automatic int ok;
      ho.a.tag = 3'd2;
      for (int n = 0; n < 20; ++n) begin
        ok = ho.randomize(v);
        `checkd(ok, 1);
        `checkd(ho.a.tag, 3'd2);
        `checkd(ho.v < 8'd5, 1);
      end
    end

    // soft, dist, foreach, solve...before and a dist in a foreach
    begin
      automatic Forms fo = new;
      automatic int ok;
      automatic int tags_seen;
      automatic int xs;
      tags_seen = 0;
      xs = 0;
      for (int n = 0; n < 200; ++n) begin
        ok = fo.randomize();
        `checkd(ok, 1);
        `checkd(fo.a.mode, M2);
        `checkd(fo.a.tag == 3'd1 || fo.a.tag == 3'd2, 1);
        foreach (fo.arr[i]) `checkd(fo.arr[i] != fo.a.tag, 1);
        `checkd(fo.y != fo.a.tag, 1);
        `checkd(fo.a.c.x == 4'd7 || fo.a.c.x == 4'd8, 1);
        tags_seen |= 1 << fo.a.tag;
        xs |= 1 << fo.a.c.x;
      end
      `checkd(tags_seen, 'b110);
      `checkd(xs, 'b110000000);
    end

    // Inside an object reached through a handle, and of the held object itself
    begin
      automatic Outer ou = new;
      automatic int ok;
      for (int n = 0; n < 50; ++n) begin
        ok = ou.randomize();
        `checkd(ok, 1);
        `checkd(ou.p.ai.mode, M1);
        `checkd(ou.ao.tag, 3'd6);
        `checkd(ou.h.kind != 2'd3, 1);
      end
    end

    // An array of non-rand handles, in another order than the rand ones
    begin
      automatic MultiRef mr = new;
      automatic mode_e sets[4][] = '{'{M0, M3}, '{}, '{M1, M2, M4}, '{M0, M1, M2, M3, M4}};
      automatic int modes_seen[4][mode_e];
      automatic int tags_seen[int];
      automatic int ok;
      for (int n = 0; n < 160; ++n) begin
        mr.rules.vals = sets[n%4];
        mr.rules.off = n % 4 == 3;
        mr.offset = n % 5;
        if (n < 120) ok = mr.randomize();
        else begin
          ok = mr.randomize() with {
            refs[1].tag > refs[0].tag;
            refs[2].mode == refs[0].mode;
            h1.kind == 2'd2;
          };
        end
        `checkd(ok, 1);
        foreach (mr.refs[i]) begin
          `checkd(mr.refs[i].mode <= M4, 1);
          foreach (sets[k, j]) begin
            if (k == n % 4 && k != 3) `checkd(mr.refs[i].mode == sets[k][j], 0);
          end
          modes_seen[n%4][mr.refs[i].mode] = n;
          tags_seen[8*i+int'(mr.refs[i].tag)] = n;
        end
        `checkd(int'(mr.refs[0].tag) + int'(mr.refs[1].tag) - int'(mr.refs[2].tag), n % 5);
        `checkd(mr.refs[2].c.x < mr.refs[0].c.x, 1);
        `checkd(mr.refs[1].c.x inside {[4'd3 : 4'd12]}, 1);
        `checkd(mr.refs[1].kind != 2'd0, 1);
        if (n >= 120) begin
          `checkd(mr.refs[1].tag > mr.refs[0].tag, 1);
          `checkd(mr.refs[2].mode, mr.refs[0].mode);
          `checkd(mr.refs[0].kind, 2'd2);
        end
      end
      // Every value that is allowed comes: of the first and second kind of ban, 3 and 5 modes
      `checkd(modes_seen[0].size(), 3);
      `checkd(modes_seen[1].size(), 5);
      `checkd(modes_seen[2].size(), 2);
      `checkd(modes_seen[3].size(), 5);
      `checkd(tags_seen.size() > 20, 1);
    end

    // Through an array element
    begin
      automatic Elems el = new;
      automatic int ok;
      automatic int tags_seen;
      tags_seen = 0;
      for (int n = 0; n < 200; ++n) begin
        el.i = n % 2;
        ok = el.randomize();
        `checkd(ok, 1);
        `checkd(el.al[el.i].tag != 3'd3, 1);
        if (el.i == 1) tags_seen |= 1 << el.al[1].tag;
      end
      `checkd(tags_seen, 'b11110111);
    end

    // Read only in randomize() with, sizing an array
    begin
      automatic Sized si = new;
      automatic int ok;
      automatic int modes_seen;
      modes_seen = 0;
      for (int n = 0; n < 200; ++n) begin
        ok = si.randomize() with {
          a.mode != M0;
          a.mode != M2;
          q.size() == 2;
        };
        `checkd(ok, 1);
        `checkd(si.a.mode != M0 && si.a.mode != M2, 1);
        `checkd(si.q.size(), 2);
        modes_seen |= 1 << si.a.mode;
      end
      `checkd(modes_seen, 'b11010);
    end

    // Another object's randomize() in pre_randomize() of one with arguments
    begin
      automatic Caller ca = new;
      automatic int ok;
      for (int n = 0; n < 20; ++n) begin
        ca.inner.a = null;
        ok = ca.randomize(v);
        `checkd(ok, 1);
        `checkd(ca.innerOk, 1);
        `checkd(ca.inner.a.mode, M3);
      end
    end

    // Calls beside the reads, with each guard true and false; every value allowed is taken
    begin
      automatic Calls tu = new;
      automatic int ok;
      automatic int lows;
      automatic int modes_seen;
      automatic int ids;
      automatic int xs;
      automatic int tags_seen;
      for (int sn = 0; sn < 2; ++sn) begin
        automatic bit side = sn[0];
        tu.g.side = side;
        tu.g.valid = side;
        tu.g.val = 3'd4;
        tu.pi.valid = side;
        tu.pi.val = 3'd6;
        tu.pt.valid = side;
        tu.pt.val = 3'd2;
        modes_seen = 0;
        lows = 0;
        xs = 0;
        tags_seen = 0;
        ids = 0;
        for (int n = 0; n < 200; ++n) begin
          ok = tu.randomize();
          `checkd(ok, 1);
          `checkd(tu.at.c.x < 4'd4, 1);
          if (!side && tu.ai.mode == M2) `checkd(tu.at.c.x >= 4'd2, 1);
          if (side && tu.at.mode == M1) `checkd(tu.ai.c.x, 4'd9);
          `checkd(tu.ai.tag != 3'd4, 1);
          `checkd(tu.at.tag != 3'd4, 1);
          if (side) foreach (tu.arr[k]) `checkd(tu.arr[k] != tu.at.tag, 1);
          if (side) begin
            `checkd(tu.ai.c.t.id, 3'd6);
            `checkd(tu.at.c.t.id, 3'd2);
          end
          if (tu.ai.mode == M2) lows |= 1 << tu.at.c.x;
          modes_seen |= 1 << tu.ai.mode;
          xs |= 1 << tu.at.c.x;
          tags_seen |= 1 << tu.ai.tag;
          ids |= 1 << tu.at.c.t.id;
        end
        `checkd(lows, side ? 'b1111 : 'b1100);
        `checkd(modes_seen, 'b11111);
        `checkd(xs, 'b1111);
        `checkd(tags_seen, 'b11101111);
        `checkd(ids, side ? 'b100 : 'b11111111);
      end
    end

    // Of a merged object's constraint: by a foreach index and of a queue element; every value
    // allowed is taken
    begin
      automatic Top tp = new;
      automatic int ok;
      automatic int xs;
      xs = 0;
      for (int n = 0; n < 200; ++n) begin
        tp.r.x = 3'd0;
        ok = tp.randomize();
        `checkd(ok, 1);
        `checkd(tp.r.x != 3'd0 && tp.r.x != 3'd7 && tp.r.x != 3'd1, 1);
        `checkd(tp.p.y, 1'b1);
        xs |= 1 << tp.r.x;
      end
      `checkd(xs, 'b01111100);
    end

    // The rand_mode off by pre_randomize(): state; on, through the second rand handle: random
    begin
      automatic Gate ga = new;
      automatic int ok;
      automatic int tags_seen;
      ga.off = 1'b1;
      ga.a.tag = 3'd3;
      for (int n = 0; n < 50; ++n) begin
        ok = ga.randomize();
        `checkd(ok, 1);
        `checkd(ga.a.tag, 3'd3);
      end
      ga.off = 1'b0;
      ga.r0.rand_mode(0);
      tags_seen = 0;
      for (int n = 0; n < 200; ++n) begin
        ok = ga.randomize();
        `checkd(ok, 1);
        `checkd(ga.a.tag != 3'd0, 1);
        tags_seen |= 1 << ga.a.tag;
      end
      `checkd(tags_seen, 'b11111110);
    end

    // Of the object randomized, and of an object whose constraint naming it is off
    begin
      automatic Self sf = new;
      automatic Modes md = new;
      automatic int ok;
      automatic int modes_seen;
      automatic int xs;
      xs = 0;
      for (int n = 0; n < 200; ++n) begin
        ok = sf.randomize();
        `checkd(ok, 1);
        `checkd(sf.v > 4'd9, 1);
        xs |= 1 << sf.v;
      end
      `checkd(xs, 'b1111110000000000);
      modes_seen = 0;
      for (int n = 0; n < 200; ++n) begin
        ok = md.randomize();
        `checkd(ok, 1);
        `checkd(md.a.mode inside {M1, M2}, 1);
        modes_seen |= 1 << md.a.mode;
      end
      `checkd(modes_seen, 'b00110);
      md.a.c_m.constraint_mode(0);
      modes_seen = 0;
      for (int n = 0; n < 200; ++n) begin
        ok = md.randomize();
        `checkd(ok, 1);
        `checkd(md.a.mode inside {M1, M2, M4}, 1);
        modes_seen |= 1 << md.a.mode;
      end
      `checkd(modes_seen, 'b10110);
    end

    // Of members no constraint of their object names
    begin
      automatic Unnamed un = new;
      automatic Mixmode mm = new;
      automatic int ok;
      automatic int modes_seen = 0;
      automatic int cs = 0;
      for (int n = 0; n < 200; ++n) begin
        ok = un.randomize();
        `checkd(ok, 1);
        modes_seen |= 1 << un.a.m;
      end
      `checkd(modes_seen, 'b11110);
      for (int n = 0; n < 200; ++n) begin
        ok = mm.randomize();
        `checkd(ok, 1);
        `checkd(mm.a.b, mm.a.c);
        cs |= 1 << mm.a.c;
      end
      `checkd(cs, 'hffff);
      mm.a.b.rand_mode(0);
      mm.a.b = 4'd9;
      for (int n = 0; n < 50; ++n) begin
        ok = mm.randomize();
        `checkd(ok, 1);
        `checkd(mm.a.b, 4'd9);
        `checkd(mm.a.c, 4'd9);
      end
    end

    // Test: bounds and operands of an object the call does not randomize, and of one it does
    begin
      automatic Operands operands = new;
      automatic OwnedBounds owned = new;
      automatic ListedBounds listed = new;
      automatic int ok;
      for (int n = 0; n < 60; ++n) begin
        operands.bounds.low = 7'(n % 5);
        operands.bounds.high = 7'(20 + n);
        operands.elements[0].low = 7'(n + 3);
        operands.elements[1].low = 7'(90 - n);
        operands.index = n % 2;
        operands.exponent = n % 3;
        ok = operands.randomize();
        `checkd(ok, 1);
        operands.check();
        ok = operands.randomize() with {
          in_range dist {
            [bounds.low : bounds.high] := 1
          };
        };
        `checkd(ok, 1);
        operands.check();
        `checkd(operands.in_range >= operands.bounds.low, 1);
        listed.bounds.low = 7'(n % 5);
        ok = listed.randomize();
        `checkd(ok, 1);
        `checkd(listed.in_range <= (n % 5 inside {1, 3} ? 7'd5 : 7'd90), 1);
        ok = owned.randomize();
        `checkd(ok, 1);
        `checkd(owned.in_range >= owned.bounds.low && owned.in_range <= owned.bounds.top, 1);
      end
    end

    // The enum takes only values of its type
    begin
      automatic CastTop ct = new;
      automatic int ok;
      for (int n = 0; n < 50; ++n) begin
        ok = ct.randomize();
        `checkd(ok, 1);
        `checkd(ct.h.a inside {CA, CB, CC}, 1'b1);
        `checkd(ct.h.k != 2'd3, 1'b1);
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
