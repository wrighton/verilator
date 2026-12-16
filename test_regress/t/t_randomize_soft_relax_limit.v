// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Soft constraints, of which t_randomize_soft_relax_limit has the solver take too long on some
// (see TAMPER_MATCH there). The last soft has the highest priority.

// Mid's soft undecided
class Prio;
  rand bit [31:0] a;
  rand bit [31:0] b;
  rand bit [31:0] c;
  constraint low {soft a == 32'h0000_1111;}
  constraint mid {soft b == 32'h0000_5a5a;}
  constraint high {soft c == 32'h0000_3333;}
  constraint hard {(a ^ c) != 32'h0000_0077;}
endclass

// The hard constraint slow by itself
class SlowHard;
  rand bit [31:0] a;
  rand bit [31:0] c;
  constraint hard {(a ^ c) != 32'h0000_0123;}
  constraint s {soft c == 32'h0000_4444;}
endclass

// Many softs on the elements of an array, with a hard sum slow by itself
class Many;
  rand bit [7:0] d[64];
  rand bit [7:0] k;
  constraint h {d.sum() with (32'(item)) == 32'(k) * 64;}
  constraint s {
    foreach (d[i]) soft d[i] == k;
    soft k == 8'h5a;
  }
endclass

// The picks of a dist undecided
class Pick;
  rand bit [31:0] x;
  rand bit [7:0] y;
  constraint c {
    x dist {32'h0000_6b6b := 3, [0 : 100] := 1};
    y < 8'd10;
  }
endclass

// Hard constraints that conflict, and a soft undecided
class Unsat;
  rand bit [7:0] a;
  rand bit [31:0] b;
  constraint h {
    a > 5;
    a < 3;
  }
  constraint s {soft b == 32'h0000_5b5b;}
endclass

// A disable soft under a guard: soft a undecided in the solve after the guard holds
class Guarded;
  rand bit [31:0] a = 8;
  rand bit [31:0] b = 9;
  rand bit g;
  constraint hard_c {b == 0;}
  constraint order_c {
    soft a == 32'h0000_1111;
    soft a + b == 32'h0000_2222;
    if (g) disable soft b;
    soft g == 1;
  }
endclass

// Only soft constraints, which cannot fail
class SoftOnly;
  rand bit [31:0] v;
  rand bit [31:0] w;
  constraint s {
    soft v == w + 1;
    soft w == 32'h0000_7c7c;
  }
endclass

// Softs enough for the conflicting ones left to be dropped at once, which is cut short
class ManySoft;
  rand bit [7:0] d[40];
  rand bit [7:0] e[40];
  constraint h {d[0] != 0;}
  constraint s {
    foreach (d[i]) soft d[i] == 8'(i);
    foreach (e[i]) soft e[i] == 8'(i + 1);
  }
endclass

// A randc variable, and a soft undecided
class Cyc;
  randc bit [1:0] r;
  rand bit [31:0] b;
  constraint h {r != 3;}
  constraint s {soft b == 32'h0000_5c5c;}
endclass

// 62 softs of high priority conflict with the hard constraint, two of low priority fit, and
// the check dropping the conflicting ones at once is cut short
class PD;
  rand bit [7:0] v;
  rand bit [7:0] u;
  rand bit [7:0] w;
  constraint h {v == 0;}
  constraint s0 {soft w == 8'd5;}
  constraint s1 {soft u == 8'd3;}
  constraint s2 {
    foreach (vals[i]) soft v == vals[i];
  }
  bit [7:0] vals[62];
  function new;
    foreach (vals[i]) vals[i] = 8'(i + 1);
  endfunction
endclass

// A randc variable whose constraint reads a state variable, and a soft switched on with it
// that is undecided
class CycR;
  randc bit [1:0] r;
  rand bit [31:0] x;
  bit [1:0] blocked = 3;
  bit soft_on = 0;
  constraint h {r != blocked;}
  constraint s {if (soft_on) soft x == 32'h0000_5e5e;}
endclass

// A soft undecided, with a dist of lower priority
class SoftPick;
  rand bit [31:0] x;
  rand bit [7:0] y;
  constraint h {x != 32'(y);}
  constraint d {y dist {8'd7 := 3, [0 : 5] := 1};}
  constraint s {soft x == 32'h0000_4f4f;}
endclass

// Element sizes the constraints leave unbounded above, so a solve bounding them holds the
// softs kept as hard constraints, one of them on a size; the soft of lowest priority conflicts
// and is undecided
class HeldAA;
  rand bit [7:0] aa[][];
  rand bit [31:0] c;
  rand bit [31:0] d;
  constraint h {
    aa.size() == 2;
    foreach (aa[i]) aa[i].size() > 0 -> aa[i][0] == 8'd1;
  }
  constraint s3 {soft c == 32'h0000_1717;}
  constraint s1 {soft c == 32'h0000_7e7e;}
  constraint s2 {soft d == 32'h0000_6d6d; soft aa[1].size() == 2;}
endclass

// A soft the hard constraints decide: it holds in any model of them. Of lower priority than
// another, which a first chunk of both checks with it
class Pinned;
  rand bit ff;
  rand int area;
  rand bit [31:0] g;
  constraint h {
    ff == (area >= 0);
    area > 100;
  }
  constraint s {soft ff == 1'b1;}
  constraint s_hi {soft g == 32'h0000_0606;}
endclass

// A soft of lowest priority the incremental solver does not decide in time, a fresh one does
class FreshSoft;
  rand bit [31:0] a;
  rand bit [31:0] b;
  constraint h {(a ^ b) != 32'h0000_0007;}
  constraint s_lo {soft a == 32'h0000_3a3a;}
  constraint s_hi {soft b == 32'h0000_0505;}
endclass

// Hard constraints slow by themselves in the first phase, fast once a is pinned, and a soft
// slow in every phase, which fits; with an array in the first phase, so the second builds its
// session afresh, relaxing the softs again
class PhasedSlow;
  rand bit [31:0] a;
  rand bit [31:0] b;
  rand bit [31:0] d;
  rand bit [7:0] q[2];
  constraint h {(a ^ b) != 32'h0000_0d0d;}
  constraint s {soft d == 32'h0000_2c2c;}
  constraint qc {q[0] != q[1];}
  constraint o {solve a, q before b;}
endclass

// A randc whose exclusions exhaust its cycle under the first phase's values, restarted, and a
// soft that always fits
class CycleSoft;
  randc bit [1:0] r;
  rand bit [1:0] x;
  rand bit [3:0] y;
  constraint h {
    r < x;
    y > {2'b00, x};
  }
  constraint s {soft y == 13;}
  constraint o {solve x before y;}
endclass

// Only a uniqueness constraint, which is hard: the soft is checked under the limit
class UniqueSoft;
  rand bit [15:0] u[3];
  constraint c {unique {u};}
  constraint s {soft u[0] == 16'h7171;}
endclass

// A soft the hard constraints force, and another: once the hard constraints are found slow, the
// check of the soft kept with them under the raised limit is cut short too, and it is kept all
// the same, the check that kept it having shown it fits
class Fits;
  rand bit ff;
  rand int area;
  rand bit [31:0] g;
  constraint h {
    ff == (area >= 0);
    area > 100;
  }
  constraint sl {soft g == 32'h0000_4141;}
  constraint sk {soft ff == 1'b1;}
endclass

// Two softs, the first kept before the second is cut short, and the hard constraints with it
class KeptCal;
  rand bit [15:0] x;
  rand bit [15:0] y;
  constraint h {x != y;}
  constraint s {
    soft x == 16'h1111;
    soft y == 16'h2222;
  }
endclass

// Hard constraints slow by themselves and a soft that conflicts with them
class MergeSolve;
  rand bit [31:0] a;
  rand bit [31:0] b;
  constraint h {(a ^ b) != 32'h0000_0e0e;}
  constraint s {soft (a ^ b) == 32'h0000_0e0e;}
endclass

// Hard constraints slow by themselves, over sizes that the tamper solver answers over the limit
class SizeCut;
  rand byte unsigned x[];
  rand byte unsigned y[];
  rand bit [31:0] a;
  rand bit [31:0] b;
  constraint h {
    (a ^ b) != 32'h0000_0e0e;
    x.size() inside {3, 8, 1024};
    y.size() inside {3, 8, 1024};
    x.size() + y.size() == 11 || x.size() == 1024 && y.size() == 1024;
  }
  constraint s {soft b == 32'h2222;}
endclass

// A soft the hard constraints force, and a sum drawn first
class PinHeld;
  rand bit [31:0] a;
  rand bit [31:0] c;
  rand bit [3:0] d[6];
  constraint h {
    (a ^ c) != 32'h0000_0246;
    c == 32'h4545;
    d.sum() with (32'(item)) == 30;
    foreach (d[i]) d[i] dist {4'd5 := 1, [0 : 15] :/ 1};
  }
  constraint s {soft c == 32'h4545;}
endclass

// A soft the hard constraints force, and members in no constraint
class FreeHeld;
  rand bit [31:0] a;
  rand bit [31:0] c;
  rand bit [15:0] f[3];
  constraint h {
    (a ^ c) != 32'h0000_0246;
    c == 32'h4545;
    f[0] == 16'h1111;
  }
  constraint s {soft c == 32'h4545;}
endclass

// Three phases, and a soft that conflicts with the hard constraints
class Phase3;
  rand bit [7:0] a;
  rand bit [7:0] b;
  rand bit [7:0] c;
  rand bit [7:0] q[3];
  constraint h {
    a < b;
    b < c;
    foreach (q[i]) q[i] < c;
  }
  constraint s {soft c == 8'd0;}
  constraint o {
    solve a before b;
    solve b before c;
  }
endclass

// KeptHolds with x forced by the hard constraints too
class KeptForced;
  rand bit [15:0] x;
  rand bit [15:0] y;
  constraint h {
    x != y;
    y == 16'h2222;
    x == 16'h1111;
  }
  constraint s {
    soft x == 16'h1111;
    soft y == 16'h2222;
  }
endclass

// MergeSolve with an array of many elements
class MergeArr;
  rand bit [31:0] a;
  rand bit [31:0] b;
  rand bit [7:0] q[300];
  constraint h {
    (a ^ b) != 32'h0000_0e0e;
    foreach (q[i]) q[i] == 8'(i * 7);
  }
  constraint s {soft (a ^ b) == 32'h0000_0e0e;}
endclass

// MergeSolve with every member's rand_mode off: a check of the values
class MergeNone;
  rand bit [31:0] a;
  rand bit [31:0] b;
  constraint h {(a ^ b) != 32'h0000_0e0e;}
  constraint s {soft (a ^ b) == 32'h0000_0e0e;}
endclass

// MergeSolve with dists on the elements of a fixed sum, drawn first
class MergePins;
  rand bit [31:0] a;
  rand bit [31:0] b;
  rand bit [3:0] d[6];
  constraint h {(a ^ b) != 32'h0000_0e0e;}
  constraint s {soft (a ^ b) == 32'h0000_0e0e;}
  constraint p {
    d.sum() with (32'(item)) == 30;
    foreach (d[i]) d[i] dist {4'd5 := 1000, [0 : 15] :/ 1};
  }
endclass

// An object of members, one in no constraint
class MergeObj;
  rand bit [7:0] v;
  rand bit [7:0] u;
endclass

// MergeSolve with members in no constraint
class MergeOwn;
  rand MergeObj objs[3];
  rand bit [31:0] a;
  rand bit [31:0] b;
  constraint h {(a ^ b) != 32'h0000_0e0e;}
  constraint s {soft (a ^ b) == 32'h0000_0e0e;}
  constraint c {foreach (objs[i]) objs[i].v < 8'd100;}
  function new;
    foreach (objs[i]) objs[i] = new;
  endfunction
endclass

// A soft the hard constraints force, dists on the elements of a fixed sum, drawn first, and
// members of objects in no constraint
class FreePins;
  rand bit [31:0] a;
  rand bit [31:0] c;
  rand bit [3:0] d[6];
  rand MergeObj objs[3];
  constraint h {
    (a ^ c) != 32'h0000_0246;
    c == 32'h4545;
    foreach (objs[i]) objs[i].v < 8'd100;
    d.sum() with (32'(item)) == 30;
    foreach (d[i]) d[i] dist {4'd5 := 1000, [0 : 15] :/ 1};
  }
  constraint s {soft c == 32'h4545;}
  function new;
    foreach (objs[i]) objs[i] = new;
  endfunction
endclass

// MergePins and MergeOwn together
class PinsOwn;
  rand MergeObj objs[3];
  rand bit [31:0] a;
  rand bit [31:0] b;
  rand bit [3:0] d[6];
  constraint c {foreach (objs[i]) objs[i].v < 8'd100;}
  constraint h {(a ^ b) != 32'h0000_0e0e;}
  constraint s {soft (a ^ b) == 32'h0000_0e0e;}
  constraint p {
    d.sum() with (32'(item)) == 30;
    foreach (d[i]) d[i] dist {4'd5 := 1000, [0 : 15] :/ 1};
  }
  function new;
    foreach (objs[i]) objs[i] = new;
  endfunction
endclass

// FreePins with members of a looser constraint, which their random values seldom break
class FirstRebuild;
  rand bit [31:0] a;
  rand bit [31:0] c;
  rand bit [3:0] d[6];
  rand MergeObj objs[3];
  constraint h {
    (a ^ c) != 32'h0000_0246;
    c == 32'h4545;
    foreach (objs[i]) objs[i].v < 8'd255;
    d.sum() with (32'(item)) == 30;
    foreach (d[i]) d[i] dist {4'd5 := 1000, [0 : 15] :/ 1};
  }
  constraint s {soft c == 32'h4545;}
  function new;
    foreach (objs[i]) objs[i] = new;
  endfunction
endclass

// KeptCal with the soft kept first forced by the hard constraints
class KeptHolds;
  rand bit [15:0] x;
  rand bit [15:0] y;
  constraint h {
    x != y;
    y == 16'h2222;
  }
  constraint s {
    soft x == 16'h1111;
    soft y == 16'h2222;
  }
endclass

// Hard constraints slow by themselves, a soft that fits them, and one that conflicts with them
class DirectSolve;
  rand bit [31:0] a;
  rand bit [31:0] b;
  rand bit [31:0] c;
  constraint h {(a ^ b) != 32'h0000_0e0e;}
  constraint s1 {soft (a ^ b) == 32'h0000_0e0e;}
  constraint s2 {soft c == 32'h0000_1234;}
endclass

// Two softs, each cut short alone after the hard constraints are found slow
class Twice;
  rand bit [31:0] a;
  rand bit [31:0] b;
  rand bit [31:0] c;
  rand bit [31:0] d;
  constraint h {(a ^ b) != 32'h0000_0123;}
  constraint s1 {soft d == 32'h0000_7777;}
  constraint s2 {soft c == 32'h0000_5a5a;}
endclass

// Hard constraints slow by themselves and a soft that holds in every solution of them
class MergeHolds;
  rand bit [31:0] a;
  rand bit [31:0] b;
  constraint h {(a ^ b) != 32'h0000_0e0e;}
  constraint s {soft (a ^ b) != 32'h0000_0e0e;}
endclass

// A soft that conflicts with the hard constraints, in phases
class PhaseUnsat;
  rand bit [15:0] a;
  rand bit [15:0] b;
  constraint h {
    a != b;
    b == 16'h2233;
  }
  constraint s {soft b == 16'h3344;}
  constraint o {solve a before b;}
endclass

// MergeSolve in phases
class PhasedDrop;
  rand bit [31:0] a;
  rand bit [31:0] b;
  constraint h {(a ^ b) != 32'h0000_0e0e;}
  constraint s {soft (a ^ b) == 32'h0000_0e0e;}
  constraint o {solve a before b;}
endclass

// Softs enough for a chunk of all of them to take twice the limit of a few
class ManyChunk;
  rand bit [7:0] d[130];
  constraint h {d[0] != 8'd1;}
  constraint s {foreach (d[i]) soft d[i] == 8'(i + 2);}
endclass

// Hard constraints slow by themselves, a soft, and dists on the elements of a fixed sum, drawn
// first after the relaxation
class SlowFree;
  rand bit [31:0] a;
  rand bit [31:0] c;
  rand bit [3:0] d[6];
  constraint hard {
    (a ^ c) != 32'h0000_0246;
    d.sum() with (32'(item)) == 30;
    foreach (d[i]) d[i] dist {4'd5 := 1000, [0 : 15] :/ 1};
  }
  constraint s {soft c == 32'h0000_4545;}
endclass

// Hard constraints slow by themselves over many elements, whose limit sized from their work is
// that of the solver at most
class HintCap;
  rand bit [15:0] h;
  rand bit [15:0] x;
  rand bit [7:0] data[1200];
  constraint hard {
    16'h1357 == h * (x | 16'h1);
    foreach (data[i]) data[i] == h[7:0];
  }
  constraint prefer {soft x == 16'h0055;}
endclass

// A soft that takes more work than the usual limit, within that of a soft checked alone
class Budget;
  rand bit [31:0] a;
  rand bit [31:0] b;
  constraint h {(a ^ b) != 32'h0000_0009;}
  constraint s {soft a == 32'h0000_2b2b;}
endclass

// A soft that conflicts with the hard constraints, between one of higher priority and one of
// lower priority that fit
class StaleEnd;
  rand bit [31:0] w;
  rand bit [31:0] y;
  rand bit [31:0] z;
  constraint h {
    y < 10;
    (w ^ z) != 32'h0000_0007;
  }
  constraint s_lo {soft z == 32'h0000_3c3c;}
  constraint s_mid {soft y == 32'h0000_0014;}
  constraint s_hi {soft w == 32'h0000_1e1e;}
endclass

// Two softs that take more work than the usual limit, and one that does not
class TwoSlow;
  rand bit [31:0] a;
  rand bit [31:0] b;
  rand bit [31:0] c;
  constraint h {(a ^ b) != 32'h0000_0003;}
  constraint s_lo {soft c == 32'h0000_0c0c;}
  constraint s_mid {soft b == 32'h0000_0b0b;}
  constraint s_hi {soft a == 32'h0000_0a0a;}
endclass

module t;
  initial begin
    automatic int drop = $test$plusargs("verilator+solver+soft+fail") ? 0 : 1;
    automatic int randomize_result;
    if ($test$plusargs("UNIQUESOFT")) begin
      automatic UniqueSoft us = new;
      randomize_result = us.randomize();
      `checkd(randomize_result, drop);
    end else if ($test$plusargs("FITS")) begin
      automatic Fits fs = new;
      randomize_result = fs.randomize();
      // The soft on g, slow to decide, is undecided: dropped, or with the fail option the call
      // returns 0
      `checkd(randomize_result, drop);
      if (drop != 0) `checkd(fs.ff, 1'b1);
    end else if ($test$plusargs("KEPTCAL")) begin
      automatic KeptCal kc = new;
      randomize_result = kc.randomize();
      `checkd(randomize_result, 1);
      `checkd(kc.x, 16'h1111);
      `checkd(kc.y, 16'h2222);
    end else if ($test$plusargs("MERGESOLVE")) begin
      automatic MergeSolve ms = new;
      repeat (2) begin
        randomize_result = ms.randomize();
        `checkd(randomize_result, 1);
        `checkd((ms.a ^ ms.b) != 32'h0000_0e0e, 1'b1);
      end
    end else if ($test$plusargs("FREEPINS")) begin
      automatic FreePins fp = new;
      automatic int fives = 0;
      randomize_result = fp.randomize();
      `checkd(randomize_result, 1);
      foreach (fp.d[i]) fives += int'(fp.d[i] == 4'd5);
      // The sum drawn first, nearly always all 5s, kept
      `checkd(fives, 6);
      // Tied to random values, not the solver's, all 0
      `checkd((fp.objs[0].u | fp.objs[1].u | fp.objs[2].u) != 8'd0, 1'b1);
    end else if ($test$plusargs("PINSOWN")) begin
      automatic PinsOwn po = new;
      randomize_result = po.randomize();
      `checkd(randomize_result, 1);
      `checkd((po.objs[0].u | po.objs[1].u | po.objs[2].u) != 8'd0, 1'b1);
    end else if ($test$plusargs("FIRSTREBUILD")) begin
      automatic FirstRebuild fr = new;
      automatic int fives = 0;
      randomize_result = fr.randomize();
      `checkd(randomize_result, 1);
      foreach (fr.d[i]) fives += int'(fr.d[i] == 4'd5);
      `checkd(fives, 6);
    end else if ($test$plusargs("KEPTFORCED")) begin
      automatic KeptForced kf = new;
      randomize_result = kf.randomize();
      `checkd(randomize_result, 1);
      `checkd(kf.x, 16'h1111);
    end else if ($test$plusargs("MERGEARR")) begin
      automatic MergeArr ma = new;
      randomize_result = ma.randomize();
      `checkd(randomize_result, 1);
      foreach (ma.q[i]) `checkd(ma.q[i], 8'(i * 7));
    end else if ($test$plusargs("MERGENONE")) begin
      automatic MergeNone mn = new;
      mn.a = 1;
      mn.b = 2;
      mn.rand_mode(0);
      randomize_result = mn.randomize();
      `checkd(randomize_result, 1);
      `checkd(mn.a, 1);
    end else if ($test$plusargs("MERGEPINS")) begin
      automatic MergePins mp = new;
      automatic int fives = 0;
      repeat (4) begin
        randomize_result = mp.randomize();
        `checkd(randomize_result, 1);
        foreach (mp.d[i]) fives += int'(mp.d[i] == 4'd5);
      end
      // Drawn by their weights, nearly always 5, not the model of the hard constraints' check
      `checkd(fives >= 20, 1'b1);
    end else if ($test$plusargs("MERGEOWN")) begin
      automatic MergeOwn mo = new;
      repeat (4) begin
        randomize_result = mo.randomize();
        `checkd(randomize_result, 1);
        // Tied to random values, not the solver's, all 0
        `checkd((mo.objs[0].u | mo.objs[1].u | mo.objs[2].u) != 8'd0, 1'b1);
      end
    end else if ($test$plusargs("SIZECUT")) begin
      automatic SizeCut sc = new;
      randomize_result = sc.randomize();
      `checkd(randomize_result, 1);
      `checkd(sc.x.size() + sc.y.size(), 11);
      `checkd(sc.b, 32'h2222);
    end else if ($test$plusargs("PINHELD")) begin
      automatic PinHeld ph = new;
      randomize_result = ph.randomize();
      `checkd(randomize_result, 1);
      $write("D=");
      foreach (ph.d[i]) $write("%0d ", ph.d[i]);
      $write("\n");
    end else if ($test$plusargs("FREEHELD")) begin
      automatic FreeHeld fh = new;
      randomize_result = fh.randomize();
      `checkd(randomize_result, 1);
      `checkd(fh.f[0], 16'h1111);
      $write("F1=%0d F2=%0d\n", fh.f[1], fh.f[2]);
    end else if ($test$plusargs("PHASE3")) begin
      automatic Phase3 p3 = new;
      randomize_result = p3.randomize();
      `checkd(randomize_result, 1);
      `checkd(p3.a < p3.b && p3.b < p3.c, 1'b1);
    end else if ($test$plusargs("KEPTHOLDS")) begin
      automatic KeptHolds kh = new;
      randomize_result = kh.randomize();
      `checkd(randomize_result, 1);
      `checkd(kh.x, 16'h1111);
      `checkd(kh.y, 16'h2222);
    end else if ($test$plusargs("DIRECTSOLVE")) begin
      automatic DirectSolve ds = new;
      randomize_result = ds.randomize();
      `checkd(randomize_result, 1);
      `checkd(ds.c, 32'h1234);
      `checkd((ds.a ^ ds.b) != 32'h0000_0e0e, 1'b1);
    end else if ($test$plusargs("TWICE")) begin
      automatic Twice tw = new;
      randomize_result = tw.randomize();
      `checkd(randomize_result, 1);
      `checkd(tw.c, 32'h5a5a);
      `checkd(tw.d, 32'h7777);
    end else if ($test$plusargs("MERGEHOLDS")) begin
      automatic MergeHolds mh = new;
      repeat (2) begin
        randomize_result = mh.randomize();
        `checkd(randomize_result, 1);
        `checkd((mh.a ^ mh.b) != 32'h0000_0e0e, 1'b1);
      end
    end else if ($test$plusargs("PHASEUNSAT")) begin
      automatic PhaseUnsat pu = new;
      randomize_result = pu.randomize();
      `checkd(randomize_result, 1);
      `checkd(pu.b, 16'h2233);
    end else if ($test$plusargs("PHASEDDROP")) begin
      automatic PhasedDrop pd = new;
      randomize_result = pd.randomize();
      `checkd(randomize_result, 1);
      `checkd((pd.a ^ pd.b) != 32'h0000_0e0e, 1'b1);
    end else if ($test$plusargs("MANYCHUNK")) begin
      automatic ManyChunk mc = new;
      randomize_result = mc.randomize();
      `checkd(randomize_result, 1);
      for (int i = 1; i < 130; ++i) `checkd(mc.d[i], 8'(i + 2));
    end else if ($test$plusargs("MANY")) begin
      automatic Many m = new;
      randomize_result = m.randomize();
      `checkd(randomize_result, 1);
      `checkd(m.k, 8'h5a);
    end else if ($test$plusargs("SLOWFREE")) begin
      automatic SlowFree sf = new;
      randomize_result = sf.randomize();
      `checkd(randomize_result, 1);
      `checkd(sf.c, 32'h4545);

    end else if ($test$plusargs("HINTCAP")) begin
      automatic HintCap hc = new;
      repeat (2) begin
        randomize_result = hc.randomize();
        `checkd(randomize_result, 1);
        `checkd(hc.x, 16'h0055);
      end
    end else if ($test$plusargs("SLOWHARD")) begin
      automatic SlowHard sh = new;
      automatic int calls = 3;
      void'($value$plusargs("SLOWHARD=%d", calls));
      repeat (calls) begin
        randomize_result = sh.randomize();
        `checkd(randomize_result, 1);
        `checkd(sh.c, 32'h4444);
      end
    end else if ($test$plusargs("PINNED")) begin
      automatic Pinned pn = new;
      randomize_result = pn.randomize();
      `checkd(randomize_result, 1);
      `checkd(pn.ff, 1'b1);
      `checkd(pn.g, 32'h0606);
    end else if ($test$plusargs("PHASED")) begin
      automatic PhasedSlow ps = new;
      randomize_result = ps.randomize();
      `checkd(randomize_result, 1);
      `checkd(ps.d, 32'h2c2c);
    end else if ($test$plusargs("CYCLESOFT")) begin
      automatic CycleSoft cs = new;
      repeat (9) begin
        randomize_result = cs.randomize();
        `checkd(randomize_result, 1);
        `checkd(cs.y, 4'd13);
      end
    end else if ($test$plusargs("BUDGET")) begin
      automatic Budget bg = new;
      randomize_result = bg.randomize();
      `checkd(randomize_result, 1);
      `checkd(bg.a, 32'h2b2b);
    end else if ($test$plusargs("STALEEND")) begin
      automatic StaleEnd se = new;
      randomize_result = se.randomize();
      `checkd(randomize_result, 1);
      `checkd(se.w, 32'h1e1e);
      `checkd(se.z, 32'h3c3c);
    end else if ($test$plusargs("TWOSLOW")) begin
      automatic TwoSlow ts = new;
      randomize_result = ts.randomize();
      `checkd(randomize_result, 1);
      `checkd(ts.c, 32'h0c0c);
      if ($test$plusargs("BOTHKEPT")) begin
        `checkd(ts.a, 32'h0a0a);
        `checkd(ts.b, 32'h0b0b);
      end
    end else if ($test$plusargs("FRESH")) begin
      automatic FreshSoft fs = new;
      randomize_result = fs.randomize();
      `checkd(randomize_result, 1);
      `checkd(fs.a, 32'h3a3a);
      `checkd(fs.b, 32'h0505);
    end else begin
      begin
        automatic Prio p = new;
        p.a = 7;
        p.b = 8;
        p.c = 9;
        randomize_result = p.randomize();
        `checkd(randomize_result, drop);
        if (drop != 0) begin
          // The undecided soft dropped alone, the higher one and the lower one kept
          `checkd(p.c, 32'h3333);
          `checkd(p.a, 32'h1111);
        end else begin
          // Left as it was
          `checkd(p.a, 7);
          `checkd(p.b, 8);
          `checkd(p.c, 9);
        end
      end
      begin
        automatic SlowHard sh = new;
        repeat (2) begin
          randomize_result = sh.randomize();
          `checkd(randomize_result, 1);
          `checkd(sh.c, 32'h4444);
        end
      end
      begin
        automatic Many m = new;
        randomize_result = m.randomize();
        `checkd(randomize_result, 1);
        `checkd(m.k, 8'h5a);
        foreach (m.d[i]) `checkd(m.d[i], m.k);
      end
      begin
        automatic Pick pk = new;
        randomize_result = pk.randomize();
        `checkd(randomize_result, 1);
        `checkd(pk.x == 32'h6b6b || pk.x <= 100, 1'b1);
        `checkd(pk.y < 10, 1'b1);
      end
      begin
        automatic Unsat u = new;
        randomize_result = u.randomize();
        `checkd(randomize_result, 0);
      end
      begin
        automatic Guarded gd = new;
        randomize_result = gd.randomize();
        `checkd(randomize_result, drop);
        if (drop != 0) begin
          `checkd(gd.b, 0);
        end else begin
          // Left as it was
          `checkd(gd.a, 8);
          `checkd(gd.b, 9);
        end
      end
      begin
        automatic SoftOnly so = new;
        randomize_result = so.randomize();
        `checkd(randomize_result, 1);
        `checkd(so.w, 32'h7c7c);
        `checkd(so.v, 32'h7c7d);
      end
      begin
        automatic ManySoft ms = new;
        randomize_result = ms.randomize();
        `checkd(randomize_result, 1);
        `checkd(ms.d[0] != 0, 1'b1);
        for (int i = 1; i < 40; ++i) `checkd(ms.d[i], 8'(i));
        foreach (ms.e[i]) `checkd(ms.e[i], 8'(i + 1));
      end
      begin
        automatic Cyc cy = new;
        automatic bit [1:0] seen[$];
        cy.r = 3;
        cy.b = 7;
        repeat (7) begin
          randomize_result = cy.randomize();
          `checkd(randomize_result, drop);
          if (drop == 0) begin
            // Left as it was
            `checkd(cy.r, 3);
            `checkd(cy.b, 7);
          end else begin
            `checkd(cy.r != 3, 1'b1);
            // Each value of the cycle once
            foreach (seen[i]) `checkd(seen[i] != cy.r, 1'b1);
            seen.push_back(cy.r);
            if (seen.size() == 3) seen.delete();
          end
        end
      end
      begin
        automatic PD pd = new;
        randomize_result = pd.randomize();
        `checkd(randomize_result, 1);
        `checkd(pd.v, 0);
        `checkd(pd.u, 3);
        `checkd(pd.w, 5);
      end
      begin
        // A success, a failure, and a success: the failure leaves the randc cycle as it was
        automatic CycR cr = new;
        automatic bit [1:0] first;
        randomize_result = cr.randomize();
        `checkd(randomize_result, 1);
        first = cr.r;
        cr.blocked = 2;
        cr.soft_on = 1;
        randomize_result = cr.randomize();
        `checkd(randomize_result, drop);
        if (drop == 0) begin
          cr.blocked = 3;
          cr.soft_on = 0;
          randomize_result = cr.randomize();
          `checkd(randomize_result, 1);
          `checkd(cr.r != first, 1'b1);
        end
      end
      begin
        automatic SoftPick sp = new;
        randomize_result = sp.randomize();
        `checkd(randomize_result, drop);
      end
      begin
        automatic HeldAA ha = new;
        ha.aa = new[1];
        ha.aa[0] = new[3];
        ha.c = 5;
        ha.d = 6;
        randomize_result = ha.randomize();
        `checkd(randomize_result, drop);
        if (drop != 0) begin
          `checkd(ha.c, 32'h7e7e);
          `checkd(ha.d, 32'h6d6d);
          `checkd(ha.aa[1].size(), 2);
        end else begin
          // Left as it was, sizes too
          `checkd(ha.c, 5);
          `checkd(ha.d, 6);
          `checkd(ha.aa.size(), 1);
          `checkd(ha.aa[0].size(), 3);
        end
      end
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
