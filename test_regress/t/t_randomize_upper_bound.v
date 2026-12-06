// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A random variable a hard constraint holds below a bound read from state takes only the values
// below it, whatever bounds, guards, constraint_mode() and rand_mode() leave it

typedef bit [1022:0] wide_t;

// As a field of a register: its value below 2^size
class Field;
  rand wide_t value;
  int unsigned m_size;
  constraint valid_c {
    if (1023 > m_size) {
      value < (wide_t'(1) << m_size);
    }
  }
  function new(int unsigned size);
    m_size = size;
  endfunction
endclass

class Reg;
  rand Field f;
  rand Field g;
  int unsigned want;
  constraint c {
    f.value == wide_t'(want);
    g.value > f.value;
  }
  function new();
    f = new(4);
    g = new(8);
  endfunction
endclass

// Of an array of them, each of its own size
class Regs;
  rand Field fa[3];
  int unsigned want;
  constraint c {foreach (fa[i]) fa[i].value == wide_t'(want + i);}
  function new();
    foreach (fa[i]) fa[i] = new(4 + i);
  endfunction
endclass

// Of the objects of an array, under a guard
class Guarded;
  rand Field fg[2];
  bit en;
  constraint c {if (en) foreach (fg[i]) fg[i].value < 3;}
  function new();
    foreach (fg[i]) fg[i] = new(8);
  endfunction
endclass

// Of an element at a random index, and of the objects of a queue
class Indexed;
  rand Field fx[2];
  rand Field fq[$];
  rand bit k;
  constraint c {fx[k].value < 2;}
  function new();
    foreach (fx[i]) fx[i] = new(8);
    repeat (2) begin
      Field f;
      f = new(4);
      fq.push_back(f);
    end
  endfunction
endclass

class Bounds;
  rand bit [64:0] x;
  rand bit [64:0] y;
  rand bit [6:0] z;
  rand bit [6:0] w;
  rand bit r;
  rand int s;
  bit [64:0] lo_lim;
  bit [64:0] hi_lim;
  bit [64:0] y_lim;
  bit [6:0] z_lim;
  bit [6:0] w_lim;
  bit en;
  int s_lim;
  rand bit [64:0] u;
  bit [64:0] lims[2];
  int lq[$];
  rand bit [64:0] t;
  bit mode;
  constraint two_c {x < hi_lim && lo_lim > x;}
  constraint incl_c {y <= y_lim;}
  constraint wide_c {z_lim >= z;}
  constraint guard_c {
    if (en) {w_lim > 0 -> w < w_lim;}
    w > 7'd20;
  }
  constraint rand_guard_c {
    if (r) y < 65'd10;
    y > 65'd100 || r;
  }
  constraint signed_c {
    s < s_lim;
    s > -5;
  }
  constraint sel_c {
    u < lims[1];
    u <= 65'(lq.size());
  }
  constraint mode_c {t < (mode ? 65'd10 : 65'd1000);}
endclass

function automatic int unsigned ones(bit [64:0] x);
  int unsigned n;
  n = 0;
  for (int i = 0; i < 4; ++i) n += 32'(x[i]);
  return n;
endfunction

// A bound in a constraint solved once the function arguments are
class FuncArg;
  rand bit [64:0] a;
  rand bit [64:0] w;
  constraint a_c {a < 65'd10;}
  constraint w_c {w < 65'd100 && (ones(a) < 3 || w == 0);}
endclass

// The bounds of an object merged into the solve of the object holding it, as of a class whose
// derived classes add constraints
class Base;
  rand bit [64:0] v;
  constraint base_c {v < 65'd16;}
endclass

class Derived extends Base;
  constraint derived_c {v > 65'd3;}
endclass

class Holder;
  rand Base b;
  constraint holder_c {b.v != 65'd5;}
  function new();
    Derived d;
    d = new;
    b = d;
  endfunction
endclass

class Limit;
  bit [7:0] limit;
endclass

// A bound an inline randomize() solves is no state (IEEE 1800-2023 18.11), of the object or
// through a class handle
class InlineMember;
  rand bit [7:0] x;
  rand Limit h;
  constraint c {
    x < h.limit;
    x == 10;
    h.limit == 20;
  }
  function new();
    h = new;
  endfunction
endclass

class InlineOwn;
  rand bit [7:0] y;
  bit [7:0] lim;
  constraint c {
    y < lim;
    y == 20;
    lim == 30;
  }
endclass

// Nor is a bound of rand_mode off, randc, or a random draw
class Modes;
  rand bit [7:0] rl;
  randc bit [3:0] rc;
  rand bit [3:0] z;
  rand bit [7:0] d;
  constraint mode_c {z <= rc;}
  constraint off_c {d < rl;}
  constraint draw_c {d < 8'($urandom_range(255, 255));}
endclass

class Leaf;
  rand bit [7:0] x;
endclass

interface Limits;
  bit [7:0] extra;
endinterface

class Cap;
  bit [7:0] limit;
endclass

// Nor is a bound read through a virtual interface
class Through;
  rand bit [7:0] x;
  Cap h;
  virtual Limits v;
  constraint c {x < (h.limit + v.extra);}
endclass

// A bound read through a handle of rand_mode off holds no variable of the storage it aliases
class Pair;
  rand Leaf held, live;
  constraint c {
    held.x < 8'd4;
    live.x == 8'd32;
  }
endclass

// The same, of an object merged into the solve of an object holding it, as of a derived class
class TaggedPair;
  rand Leaf held, live;
  rand bit tag;
  constraint c {
    held.x < 8'd4;
    live.x == 8'd32;
  }
endclass

class DerivedPair extends TaggedPair;
  constraint d {tag == 1;}
endclass

class PairHolder;
  rand TaggedPair p;
  constraint c {p.tag == 1;}
endclass

class Sized;
  rand byte unsigned q[];
endclass

// A variable of 64 bits whose bound leaves it all its values, which are not numbered, solved
class Full64;
  rand bit [63:0] q;
  bit [63:0] lim;
  constraint c {q <= lim;}
endclass

// A bound of a variable two handles to one object reach holds the one variable
class AliasBound;
  rand Leaf a, b;
  rand bit [7:0] y;
  constraint c {
    a.x < 8'd4;
    b.x != 8'd2;
    y == a.x;
  }
endclass

// Nor is a size the solve sets a bound
class SizeHolder;
  rand Sized h;
  rand bit [31:0] x;
  function new();
    h = new;
  endfunction
endclass

module t;
  Limits limits ();

  // Test: bounds an inline randomize() solves, of rand_mode off, randc, or a random draw, through
  // a handle of rand_mode off on aliased storage, or of a size the solve sets
  initial begin
    InlineMember im;
    InlineOwn io;
    Modes md;
    Pair pr;
    PairHolder ph;
    DerivedPair dp;
    SizeHolder sh;
    Through th;
    int randomize_result;
    im = new;
    repeat (5) begin
      im.h.limit = 2;
      randomize_result = im.randomize(x, h.limit);
      `checkd(randomize_result, 1);
      `checkd(im.h.limit, 20);
      `checkd(im.x, 10);
    end
    io = new;
    io.lim = 3;
    randomize_result = io.randomize(y, lim);
    `checkd(randomize_result, 1);
    `checkd(io.lim, 30);
    `checkd(io.y, 20);
    md = new;
    md.rl = 8'd50;
    md.rl.rand_mode(0);
    repeat (5) begin
      randomize_result = md.randomize();
      `checkd(randomize_result, 1);
      `checkd(md.z <= md.rc, 1);
      `checkd(md.d < 8'd50, 1);
    end
    pr = new;
    pr.live = new;
    pr.held = pr.live;
    pr.live.x = 1;
    pr.held.rand_mode(0);
    randomize_result = pr.randomize();
    `checkd(randomize_result, 1);
    `checkd(pr.live.x, 32);
    ph = new;
    dp = new;
    ph.p = dp;
    dp.live = new;
    dp.held = dp.live;
    dp.live.x = 1;
    dp.held.rand_mode(0);
    randomize_result = ph.randomize();
    `checkd(randomize_result, 1);
    sh = new;
    randomize_result = sh.randomize() with {
      h.q.size() == 20;
      x <= $unsigned(h.q.size());
      x == 32'd10;
    };
    `checkd(randomize_result, 1);
    `checkd(sh.x, 10);
    `checkd(sh.h.q.size(), 20);
    th = new;
    th.h = new;
    th.h.limit = 8'd10;
    th.v = limits;
    limits.extra = 8'd5;
    repeat (5) begin
      randomize_result = th.randomize();
      `checkd(randomize_result, 1);
      `checkd(th.x < 8'd15, 1);
    end
  end

  // Test: a bound solved after function arguments, and the bounds of a merged object
  initial begin
    FuncArg fa;
    Holder h;
    int randomize_result;
    fa = new;
    h = new;
    repeat (10) begin
      randomize_result = fa.randomize();
      `checkd(randomize_result, 1);
      `checkd(fa.a < 65'd10 && fa.w < 65'd100 && (ones(fa.a) < 3 || fa.w == 0), 1);
      randomize_result = h.randomize();
      `checkd(randomize_result, 1);
      `checkd(h.b.v > 65'd3 && h.b.v < 65'd16 && h.b.v != 65'd5, 1);
    end
  end
  // Test: register fields, bounded through member objects
  initial begin
    Reg rg;
    int randomize_result;
    rg = new;
    rg.want = 9;
    randomize_result = rg.randomize();
    `checkd(randomize_result, 1);
    `checkh(rg.f.value, wide_t'(9));
    `checkd(rg.g.value > rg.f.value, 1);
    `checkd(rg.g.value < wide_t'(256), 1);
    // Beyond the bound
    rg.want = 20;
    randomize_result = rg.randomize();
    `checkd(randomize_result, 0);
    // The bound off, the value takes it
    rg.f.valid_c.constraint_mode(0);
    randomize_result = rg.randomize();
    `checkd(randomize_result, 1);
    `checkh(rg.f.value, wide_t'(20));
    rg.f.valid_c.constraint_mode(1);
    // A bound of the state at each call
    rg.f.m_size = 6;
    randomize_result = rg.randomize();
    `checkd(randomize_result, 1);
    `checkh(rg.f.value, wide_t'(20));
    // rand_mode off, the value beyond the bound
    rg.f.m_size = 4;
    rg.f.value.rand_mode(0);
    randomize_result = rg.randomize();
    `checkd(randomize_result, 0);
    rg.f.value.rand_mode(1);
    // The whole width
    rg.f.m_size = 1023;
    rg.g.m_size = 1023;
    rg.want = 32'hffffffff;
    randomize_result = rg.randomize();
    `checkd(randomize_result, 1);
    `checkh(rg.f.value, wide_t'(32'hffffffff));
  end

  // Test: fields of the objects of an array
  initial begin
    Regs rs;
    int randomize_result;
    rs = new;
    rs.want = 15;
    randomize_result = rs.randomize();
    `checkd(randomize_result, 1);
    `checkh(rs.fa[2].value, wide_t'(17));
    rs.want = 16;
    randomize_result = rs.randomize();
    `checkd(randomize_result, 0);
    rs.fa[0].m_size = 5;
    randomize_result = rs.randomize();
    `checkd(randomize_result, 1);
    `checkh(rs.fa[0].value, wide_t'(16));
    // An element of none
    rs.fa[1] = null;
    randomize_result = rs.randomize();
    `checkd(randomize_result, 0);
  end

  // Test: fields of the objects of an array, bounded under a guard
  initial begin
    Guarded gd;
    bit past;
    int randomize_result;
    gd = new;
    gd.en = 1;
    repeat (20) begin
      randomize_result = gd.randomize();
      `checkd(randomize_result, 1);
      `checkd(gd.fg[0].value < 3 && gd.fg[1].value < 3, 1);
    end
    gd.en = 0;
    repeat (20) begin
      randomize_result = gd.randomize();
      `checkd(randomize_result, 1);
      `checkd(gd.fg[0].value < 256 && gd.fg[1].value < 256, 1);
      past |= gd.fg[0].value >= 3;
    end
    `checkd(past, 1);
  end

  // Test: a field of an element at a random index, fields of the objects of a queue
  initial begin
    Indexed ix;
    int randomize_result;
    ix = new;
    repeat (10) begin
      randomize_result = ix.randomize();
      `checkd(randomize_result, 1);
      `checkd(ix.fx[ix.k].value < 2, 1);
      `checkd(ix.fq[0].value < 16 && ix.fq[1].value < 16, 1);
    end
  end

  // Test: all 64-bit values, solved; one object through two handles
  initial begin
    Full64 full;
    AliasBound ab;
    Leaf leaf;
    int randomize_result;
    bit high;
    full = new;
    full.lim = '1;
    repeat (20) begin
      randomize_result = full.randomize();
      `checkd(randomize_result, 1);
      `checkd(full.q <= full.lim, 1);
      high |= full.q[63];
    end
    `checkd(high, 1);
    ab = new;
    leaf = new;
    ab.a = leaf;
    ab.b = leaf;
    repeat (10) begin
      randomize_result = ab.randomize();
      `checkd(randomize_result, 1);
      `checkd(leaf.x < 8'd4 && leaf.x != 8'd2, 1);
      `checkd(ab.y, leaf.x);
    end
  end

  // Test: std::randomize() of a variable
  initial begin
    bit [98:0] v;
    int randomize_result;
    repeat (10) begin
      randomize_result = std::randomize(v) with {v < 99'd5;};
      `checkd(randomize_result, 1);
      `checkd(v < 99'd5, 1);
    end
  end

  // Test: several bounds, inclusive, reversed, wider than the variable, guarded, signed, chosen
  // by state
  initial begin
    Bounds b;
    int randomize_result;
    bit past;
    b = new;
    b.hi_lim = 65'h1_0000_0000_0000_0000;
    b.y_lim = 65'h1_ffff_ffff_ffff_ffff;
    b.lo_lim = 65'd3;
    b.z_lim = 7'd127;
    b.w_lim = 7'd30;
    b.en = 1;
    b.s_lim = 5;
    b.lims[1] = 65'd50;
    b.lq = '{1, 2, 3, 4, 5, 6, 7};
    repeat (20) begin
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      `checkd(b.x < 65'd3, 1);
      `checkd(b.y <= b.y_lim, 1);
      `checkd(b.w > 7'd20 && b.w < 7'd30, 1);
      `checkd(b.r ? b.y < 65'd10 : b.y > 65'd100, 1);
      `checkd(b.s > -5 && b.s < 5, 1);
      `checkd(b.u <= 65'd7, 1);
    end
    // A bound chosen by state
    b.mode = 1;
    repeat (5) begin
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      `checkd(b.t < 65'd10, 1);
    end
    b.mode = 0;
    repeat (20) begin
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      `checkd(b.t < 65'd1000, 1);
      past |= b.t >= 65'd10;
    end
    `checkd(past, 1);
    // Inclusive of a bound of zero
    b.y_lim = 65'd0;
    randomize_result = b.randomize();
    `checkd(randomize_result, 1);
    `checkh(b.y, 65'd0);
    `checkd(b.r, 1);
    // A bound of zero holds none
    b.y_lim = 65'd500;
    b.lo_lim = 65'd0;
    randomize_result = b.randomize();
    `checkd(randomize_result, 0);
    b.lo_lim = 65'd3;
    // Unguarded, a value past the bound
    b.en = 0;
    b.w_lim = 7'd1;
    repeat (20) begin
      randomize_result = b.randomize();
      `checkd(randomize_result, 1);
      `checkd(b.w > 7'd20, 1);
    end
    b.en = 1;
    randomize_result = b.randomize();
    `checkd(randomize_result, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
