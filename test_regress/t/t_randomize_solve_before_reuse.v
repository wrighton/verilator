// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// A phased solve...before (IEEE 1800-2023 18.5.9) of scalar layers keeps one
// solver base across its phases; the driver counts the bases built

// Every layer accepts nearly any value, so each phase keeps the base the first built
class Keep;
  rand bit [6:0] a;
  rand bit [6:0] b;
  rand bit [6:0] c;
  constraint c_order {
    solve a before b;
    solve b before c;
  }
  constraint c_hard {
    b != a;
    c != b;
  }
  constraint c_soft_a {soft a != 7'd5;}
  constraint c_soft_c {soft c != 7'd9;}
endclass

// A random trial value almost never fits len, whose bound is no range of len alone, so after
// one round of trials its phase is solved afresh without trials, even as the constraint's
// bound changes between calls, until it is tried again
class Narrow;
  rand bit [3:0] k;
  rand int len;
  int lim;
  constraint c_order {solve k before len;}
  constraint c_bound {$unsigned(len - 1) < $unsigned(lim);}
  constraint c_hard {len != 32'(k);}
endclass

// With the bound a range of len, each trial value is of the range, so nearly every one fits
class NarrowRanged;
  rand bit [3:0] k;
  rand int len;
  int lim;
  constraint c_order {solve k before len;}
  constraint c_bound {len inside {[1 : lim]};}
  constraint c_hard {len != 32'(k);}
endclass

// A variable ordered first equal to one of a wider range takes the values of both ranges only,
// each of which fits, so its first trial does
class Intersect;
  rand bit [7:0] ia;
  rand bit [7:0] ib;
  rand bit [7:0] ic;
  constraint c_order {solve ia before ic;}
  constraint c_eq {
    ia == ib;
    ic != ia;
  }
  constraint c_a {ia inside {[0 : 9]};}
  constraint c_b {ib inside {[5 : 20]};}
endclass

// A class sharing an ordered base with another ordered class shares the order of the base, so
// its variable equal to a ranged one takes that range, each value of which fits
class SiblingRoot;
  rand bit [30:0] sa;
  rand bit [3:0] sw;
  constraint c_order {
    sw inside {[1 : 8]};
    solve sa before sw;
  }
endclass

class SiblingMiddle extends SiblingRoot;
endclass

// Ordered by a class never randomized: its order still decides the setup of the others
class SiblingOrdered extends SiblingMiddle;
  rand bit sz;
  constraint c_leaf {
    sz == sw[0];
    solve sw before sz;
  }
endclass

class SiblingEquals extends SiblingMiddle;
  rand bit [30:0] sb;
  constraint c_eq {
    sa == sb;
    sb inside {3, 21, 547};
  }
endclass

// A variable ordered only in a randomize() with, equal to a ranged one, takes that range too
class InlineEquals;
  rand bit [30:0] ea;
  rand bit [30:0] eb;
  rand bit [3:0] ew;
  constraint c_eq {
    ea == eb;
    eb inside {3, 21, 547};
  }
endclass

// Variables a hard constraint holds equal to a constant or to state, of the class or of a
// randomize() with, have one value each, which their trials take, so each trial of the others
// fits as often as their own constraints allow; a new object each call, as for each
// transaction, keeps no counts of trials
class Fixed;
  rand bit [3:0] fa;
  rand bit [3:0] fb;
  rand bit [12:0] id;
  rand bit [11:0] tag;
  rand bit [94:0] wide;
  rand bit [66:0] w67;
  rand bit [94:0] wide_left;
  rand bit [79:0] part;
  bit [11:0] want_tag;
  bit [66:0] want_w67;
  constraint c_order {solve fa before fb;}
  constraint c_ab {fb != fa;}
  constraint c_tag {want_tag == tag;}
  constraint c_wide {wide == 95'h7_0000_0000_0000_0005;}
  constraint c_w67 {want_w67 == w67;}
  constraint c_wide_left {95'h5_0000_0000_0000_0007 == wide_left;}
  constraint c_part {part[71:68] == 4'ha;}
endclass

// A wide variable held whole, beside phases whose trials fit one in sixteen
class WideHeld;
  rand bit [3:0] fa;
  rand bit [3:0] fb;
  rand bit [8191:0] w;
  constraint c_w {w == '1;}
  constraint c_order {solve fa before fb;}
  constraint c_ab {fb == fa + 1;}
endclass

// Held by a value of the calling object's of a randomize() with, beside phases whose trials fit
// one in sixteen
class Burst;
  rand bit [3:0] fa;
  rand bit [3:0] fb;
  rand bit [94:0] len;
  constraint c_order {solve fa before fb;}
  constraint c_ab {fb != fa;}
endclass

class BurstSeq;
  bit [94:0] arlen;
  Burst req;
  function int go(int i);
    req = new;
    arlen = 95'(i) * 95'h1_0000_0000_0001;
    return req.randomize() with {len == arlen + 1;};
  endfunction
endclass

// A variable held whole, of a phase before another reading it, and a constraint holding one
// that is turned off
class HeldEarly;
  rand bit [71:0] hw;
  rand bit [71:0] hx;
  rand bit [3:0] fa;
  constraint c_hw {hw == 72'h3c_0000_0000_0000_0001;}
  constraint c_order {solve hw before hx; solve hx before fa;}
  constraint c_hx {hx == hw + 1;}
endclass

// Ordering only the arguments of a std::randomize(), never the class
class StdOrders;
  int sa;
  int sb;
  function int pick();
    return std::randomize(
        sa, sb
    ) with {
      sa < sb;
      solve sa before sb;
    };
  endfunction
endclass

module t;
  initial begin
    int calls;
    if ($test$plusargs("decay")) begin
      // Trials that always fit, then trials that almost never do
      Narrow n;
      int rc;
      n = new;
      n.lim = 16;
      n.c_bound.constraint_mode(0);
      repeat (300) begin
        rc = n.randomize();
        `checkd(rc, 1);
      end
      n.c_bound.constraint_mode(1);
      repeat (100) begin
        rc = n.randomize();
        `checkd(rc, 1);
        `check_range(n.len, 1, 16);
      end
    end
    else if ($value$plusargs("narrow=%d", calls)) begin
      Narrow n;
      int rc;
      n = new;
      for (int i = 0; i < calls; ++i) begin
        n.lim = 10 + i % 7;
        rc = n.randomize();
        `checkd(rc, 1);
        `check_range(n.len, 1, n.lim);
        `checkd(n.len != 32'(n.k), 1);
      end
    end
    else if ($value$plusargs("intersect=%d", calls)) begin
      Intersect n;
      int rc;
      n = new;
      repeat (calls) begin
        rc = n.randomize();
        `checkd(rc, 1);
        `check_range(n.ia, 5, 9);
        `checkd(n.ib, n.ia);
        `checkd(n.ic != n.ia, 1'b1);
      end
    end
    else if ($value$plusargs("sibling=%d", calls)) begin
      SiblingEquals e;
      int rc;
      e = new;
      repeat (calls) begin
        rc = e.randomize();
        `checkd(rc, 1);
        `checkd(e.sa, e.sb);
        `checkd(e.sa inside {3, 21, 547}, 1'b1);
      end
    end
    else if ($value$plusargs("inline=%d", calls)) begin
      InlineEquals e;
      int rc;
      e = new;
      repeat (calls) begin
        rc = e.randomize() with {
          solve ea before ew;
          ew inside {[1 : 8]};
        };
        `checkd(rc, 1);
        `checkd(e.ea, e.eb);
        `checkd(e.ea inside {3, 21, 547}, 1'b1);
      end
    end
    else if ($value$plusargs("fixed=%d", calls)) begin
      Fixed f;
      int rc;
      bit [12:0] want;
      for (int i = 0; i < calls; ++i) begin
        want = 13'(i * 37);
        f = new;
        f.want_tag = 12'(i * 101);
        f.want_w67 = {3'(i), 64'(i) * 64'h9e37_79b9_7f4a_7c15};
        rc = f.randomize() with {id == want;};
        `checkd(rc, 1);
        `checkd(f.id, want);
        `checkd(f.tag, f.want_tag);
        `checkh(f.w67, f.want_w67);
        `checkh(f.wide, 95'h7_0000_0000_0000_0005);
        `checkh(f.wide_left, 95'h5_0000_0000_0000_0007);
        `checkh(f.part[71:68], 4'ha);
        `checkd(f.fb != f.fa, 1'b1);
      end
    end
    else if ($value$plusargs("widehold=%d", calls)) begin
      WideHeld h;
      int rc;
      for (int i = 0; i < calls; ++i) begin
        h = new;
        rc = h.randomize();
        `checkd(rc, 1);
        `checkd(&h.w, 1'b1);
        `checkd(h.fb, 4'(h.fa + 1));
      end
    end
    else if ($value$plusargs("caller=%d", calls)) begin
      automatic BurstSeq seq = new;
      for (int i = 0; i < calls; ++i) begin
        `checkd(seq.go(i), 1);
        `checkh(seq.req.len, seq.arlen + 1);
        `checkd(seq.req.fb != seq.req.fa, 1'b1);
      end
    end
    else if ($value$plusargs("heldearly=%d", calls)) begin
      automatic HeldEarly h = new;
      automatic int rc;
      automatic int varied = 0;
      for (int i = 0; i < calls; ++i) begin
        rc = h.randomize();
        `checkd(rc, 1);
        `checkh(h.hw, 72'h3c_0000_0000_0000_0001);
        `checkh(h.hx, 72'h3c_0000_0000_0000_0002);
      end
      h.c_hw.constraint_mode(0);
      for (int i = 0; i < calls; ++i) begin
        rc = h.randomize();
        `checkd(rc, 1);
        `checkh(h.hx, h.hw + 1);
        if (h.hw != 72'h3c_0000_0000_0000_0001) ++varied;
      end
      `checkd(varied > 0, 1'b1);
    end
    else if ($value$plusargs("ranged=%d", calls)) begin
      NarrowRanged n;
      int rc;
      n = new;
      for (int i = 0; i < calls; ++i) begin
        n.lim = 10 + i % 7;
        rc = n.randomize();
        `checkd(rc, 1);
        `check_range(n.len, 1, n.lim);
        `checkd(n.len != 32'(n.k), 1);
      end
    end
    else begin
      Keep k;
      int rc;
      k = new;
      repeat (50) begin
        rc = k.randomize();
        `checkd(rc, 1);
        `checkd(k.b != k.a && k.c != k.b && k.a != 5 && k.c != 9, 1);
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
