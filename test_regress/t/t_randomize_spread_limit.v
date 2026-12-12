// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A wide product of narrower variables: a random value of the product alone is hard to
// factor. The size of q is solved first, so a main check follows that spreading within
// one randomize().
class Product;
  rand int x;
  rand int unsigned y;
  rand bit signed [64:0] r;
  rand int n;
  rand bit [7:0] q[];
  constraint c {
    r == (x * y);
    n > 0;
    n < 8;
    q.size() == n;
    foreach (q[i]) q[i] < 8'd10;
  }
endclass

// A wide remainder that must be small
class Remainder;
  rand bit [64:0] x;
  rand bit [64:0] y;
  rand bit [7:0] r;
  constraint c {
    y != 0;
    65'(r) == x % y;
  }
endclass

// A dist of an expression, drawn by its weights after the solution is found
class Drawn;
  rand bit [31:0] a;
  rand bit [31:0] b;
  constraint c {
    (a ^ 32'h55) dist {[0 : 9] :/ 1, [10 : 1000] :/ 1};
    b == a * 3;
  }
endclass

// Elements of which a third of the values are ruled out: spreading is cut short with none
// kept, and the solution is found again, with random hashes, in a fresh session (R501)
class Thirds;
  rand bit [7:0] d[];
  constraint c {
    d.size() == 500;
    foreach (d[i]) d[i] % 3 != 0;
  }
endclass

// A space too large for UniGen2 to enumerate its cells, so its samples are moved toward a
// uniform draw and its chain of guards spread again, each in a transaction of its own
class Large;
  rand bit [115:0] w;
  rand bit [3:0] sel;
  rand bit [15:0] d;
  rand bit [7:0] a;
  rand bit [7:0] b;
  constraint c_w {w[3:0] != 4'd0;}
  constraint c_couple {a != b;}
  constraint c_chain {
    if (sel == 0) d == 0;
    else if (sel == 1) d inside {[1 : 63]};
    else d inside {[64 : 129]};
  }
endclass

// An object of members, one in no constraint
class CutObj;
  rand bit [7:0] v;
  rand bit [7:0] u;
endclass

// Hard constraints slow by themselves, and members of objects in no constraint
class SpreadCut;
  rand CutObj objs[3];
  rand bit [31:0] a;
  rand bit [31:0] b;
  constraint h {(a ^ b) != 32'h0000_0e0e;}
  constraint c {foreach (objs[i]) objs[i].v < 8'd100;}
  function new;
    foreach (objs[i]) objs[i] = new;
  endfunction
endclass

// An object of members, one hard-constrained, one in no constraint
class PinObj;
  rand bit [7:0] pinned;
  rand bit [7:0] free_u;
  rand bit [7:0] v;
  constraint own {pinned == 8'h23;}
endclass

// SpreadCut, its objects with constraints of their own
class NestedCut;
  rand PinObj objs[3];
  rand bit [31:0] a;
  rand bit [31:0] b;
  constraint h {(a ^ b) != 32'h0000_0e0e;}
  constraint c {foreach (objs[i]) objs[i].v < 8'd100;}
  function new;
    foreach (objs[i]) objs[i] = new;
  endfunction
endclass

// SpreadCut with a dist
class DistFree;
  rand CutObj objs[3];
  rand bit [31:0] a;
  rand bit [31:0] b;
  rand bit [7:0] d;
  constraint h {(a ^ b) != 32'h0000_0e0e;}
  constraint c {foreach (objs[i]) objs[i].v < 8'd100;}
  constraint dc {(d ^ 8'h55) dist {[0 : 15] :/ 100, [16 : 127] :/ 1};}
  function new;
    foreach (objs[i]) objs[i] = new;
  endfunction
endclass

// Four dists, drawn one by one after their first trials checked together are cut short
class FourDist;
  rand bit [7:0] a;
  rand bit [7:0] b;
  rand bit [7:0] c;
  rand bit [7:0] d;
  rand bit [15:0] salt;
  constraint k {
    salt[0] == a[0];
    (a ^ 8'h55) dist {0 := 1, 127 := 1};
    (b ^ 8'h55) dist {0 := 1, 127 := 1};
    (c ^ 8'h55) dist {0 := 1, 127 := 1};
    (d ^ 8'h55) dist {0 := 1, 127 := 1};
  }
endclass

// Sizes, a sum drawn first, and members the spreading spreads
class StalePins;
  rand byte unsigned u[];
  rand byte unsigned v[];
  rand bit [3:0] d[6];
  rand bit [7:0] x;
  rand bit [7:0] y;
  constraint h {
    u.size() inside {3, 8, 1024};
    v.size() inside {3, 8, 1024};
    u.size() + v.size() == 11 || u.size() == 1024 && v.size() == 1024;
    d.sum() with (32'(item)) == 30;
    foreach (d[i]) d[i] inside {[0 : 10]};
    x != y;
  }
endclass

// Many dists, whose first trials, checked together, the tamper solver cuts short
class MassDist;
  rand bit [7:0] a[64];
  rand bit [15:0] salt;
  constraint c {
    salt[0] == a[0][0];
    foreach (a[i]) (a[i] ^ 8'h55) dist {0 := 1, 127 := 1};
  }
endclass

// Thirds, of a few elements, whose spreading the tamper solver cuts short
class FewThirds;
  rand bit [7:0] d[];
  constraint c {
    d.size() == 20;
    foreach (d[i]) d[i] % 3 != 0;
  }
endclass

// A dist drawn after the solve and a dist picked ahead of it
class MixPick;
  rand bit [7:0] a, b, c;
  constraint k {
    (a ^ 8'h55) dist {[0 : 9] :/ 1, [10 : 200] :/ 1};
    b dist {[0 : 9] :/ 1, [10 : 255] :/ 1};
    b != c;
    c < 8'd100;
  }
endclass

module t;
  initial begin
    // t_randomize_spread_limit runs the +MIXPICK rows alone
    if ($test$plusargs("SPREADCUT")) begin
      // Two objects of one class
      automatic SpreadCut scs[2];
      foreach (scs[k]) scs[k] = new;
      for (int round = 0; round < 2; ++round) begin
        foreach (scs[k]) begin
          // Plainly, then with an inline constraint
          automatic int v = round == 0 ? scs[k].randomize()
                                       : scs[k].randomize() with {a != 32'h0;};
          `checkd(v, 1);
          `checkd((scs[k].a ^ scs[k].b) != 32'h0000_0e0e, 1'b1);
          foreach (scs[k].objs[i]) `checkd(scs[k].objs[i].v < 8'd100, 1'b1);
        end
      end
    end else if ($test$plusargs("NESTEDCUT")) begin
      automatic NestedCut nc = new;
      repeat (4) begin
        automatic int v = nc.randomize();
        `checkd(v, 1);
        foreach (nc.objs[i]) `checkd(nc.objs[i].pinned, 8'h23);
      end
    end else if ($test$plusargs("DISTFREE")) begin
      automatic DistFree df = new;
      automatic int v = df.randomize();
      `checkd(v, 1);
      // The weighted draw of the dist kept
      `checkd((df.d ^ 8'h55) < 8'd16, 1'b1);
    end else if ($test$plusargs("FOURDIST")) begin
      automatic FourDist fd = new;
      automatic int v;
      fd.srandom(31);
      v = fd.randomize();
      `checkd(v, 1);
    end else if ($test$plusargs("STALE")) begin
      automatic StalePins sp = new;
      automatic int v;
      automatic int sum = 0;
      v = sp.randomize();
      `checkd(v, 1);
      `checkd(sp.u.size() + sp.v.size(), 11);
      foreach (sp.d[i]) sum += int'(sp.d[i]);
      `checkd(sum, 30);
      `checkd(sp.x != sp.y, 1'b1);
    end else if ($test$plusargs("MASS")) begin
      automatic MassDist md = new;
      automatic int v;
      md.srandom(31);
      v = md.randomize();
      `checkd(v, 1);
      foreach (md.a[i]) `checkd(md.a[i] == 8'h55 || md.a[i] == 8'h2a, 1'b1);
    end else if ($test$plusargs("HASHED_CUT")) begin
      automatic FewThirds h = new;
      automatic int v;
      h.srandom(1);
      v = h.randomize();
      `checkd(v, 1);
      foreach (h.d[i]) `checkd(h.d[i] % 3 != 0, 1'b1);
    end else if ($test$plusargs("MIXPICK")) begin
      automatic MixPick mp = new;
      automatic int low_b = 0;
      mp.srandom(3);
      repeat (60) begin
        automatic int rc = mp.randomize();
        `checkd(rc, 1);
        low_b += int'(mp.b < 10);
      end
      // The pick of b holds also in the session built again after a's draw is cut short: about
      // half of the calls, rather than none
      `checkd(low_b >= 15 && low_b <= 45, 1'b1);
    end else if ($test$plusargs("LARGE")) begin
      automatic Large lg = new;
      repeat (5) begin
        automatic int rc = lg.randomize();
        `checkd(rc, 1);
        `checkd(lg.w[3:0] != 4'd0 && lg.a != lg.b, 1'b1);
        `checkd(lg.sel != 0 || lg.d == 0, 1'b1);
      end
    end else begin
      begin
        automatic Product p = new;
        int v;
        v = p.randomize();
        `checkd(v, 1);
        `checkd(p.r == (p.x * p.y), 1'b1);
        `checkd(p.n != 0, 1'b1);
        `checkd(p.q.size(), p.n);
        foreach (p.q[i]) `checkd(p.q[i] < 8'd10, 1'b1);
      end

      begin
        automatic Drawn dr = new;
        int v;
        v = dr.randomize();
        `checkd(v, 1);
        `checkd((dr.a ^ 32'h55) <= 1000 && dr.b == dr.a * 3, 1'b1);
      end

      begin
        automatic Remainder m = new;
        int v;
        v = m.randomize();
        `checkd(v, 1);
        `checkd(m.y != 0, 1'b1);
        `checkd(65'(m.r) == m.x % m.y, 1'b1);
        // Checks the values found, with nothing to spread
        v = m.randomize(null);
        `checkd(v, 1);
      end

      begin
        automatic Thirds h = new;
        automatic int seen[int];
        automatic int ones = 0;
        int v;
        h.srandom(1);
        v = h.randomize();
        `checkd(v, 1);
        foreach (h.d[i]) begin
          `checkd(h.d[i] % 3 != 0, 1'b1);
          seen[int'(h.d[i])] = 1;
          ones += $countones(h.d[i]);
        end
        // Spread over the 170 values allowed, near half of the 4000 bits set
        `checkd(seen.num() > 130, 1'b1);
        `checkd(ones > 1600 && ones < 2400, 1'b1);
      end
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
