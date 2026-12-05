// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Weights against a sum near its most
class Against;
  rand bit [7:0] z[16];
  constraint c {
    foreach (z[i])
    z[i] dist {
      [0 : 9] :/ 1000,
      [10 : 19] :/ 1
    };
    z.sum() with (16'(item)) == 16'd300;
  }
endclass

// Of many elements, weights against a sum near its most, whose odds far from the likeliest
// sums are below the least double
class Tight;
  rand bit [7:0] u[128];
  constraint c {
    foreach (u[i])
    u[i] dist {
      [1 : 5] := 1000,
      [6 : 10] := 1
    };
    u.sum() with (32'(item)) == 1200;
  }
endclass

// Of a sum too large to draw exactly, drawn by a chain of moves
class Large;
  rand bit [15:0] c[64];
  constraint c_c {
    foreach (c[i])
    c[i] dist {
      [0 : 255] :/ 1,
      [256 : 1023] :/ 3
    };
    c.sum() with (32'(item)) == 20000;
  }
endclass

// A sum drawn before, beside a variable the solve spreads
class Beside;
  rand bit [7:0] s[8];
  rand bit [7:0] o;
  constraint c {
    foreach (s[i])
    s[i] dist {
      [0 : 9] :/ 1,
      [10 : 19] :/ 2
    };
    s.sum() with (16'(item)) == 16'd90;
    o < 8'd200;
  }
endclass

// A constraint between elements, which most draws of the sum alone break
class Related;
  rand bit [7:0] f[8];
  constraint c {
    foreach (f[i])
    f[i] dist {
      [0 : 9] :/ 1,
      [10 : 19] :/ 3
    };
    f.sum() with (16'(item)) == 16'd80;
    f[0] == f[1] + 8'd1;
  }
endclass

// Elements of a dist of runs of values apart, of a sum drawn exactly
class Apart;
  rand bit [7:0] g[8];
  constraint c {
    foreach (g[i])
    g[i] dist {
      1 :/ 94,
      [120 : 128] :/ 6
    };
    g.sum() with (16'(item)) == 16'd250;
  }
endclass

// Of a sum too large to draw exactly, of two runs of values apart: drawn by runs
class ApartWide;
  rand bit [15:0] a[20];
  constraint c {
    foreach (a[i])
    a[i] dist {
      1 :/ 50,
      [60000 : 65535] :/ 50
    };
    a.sum() with (32'(item)) == 60019;
  }
endclass

// Of two runs apart, too many to count exactly: drawn by how many each run holds
class MaxMode;
  rand bit [7:0] m[512];
  constraint c {
    foreach (m[i])
    m[i] dist {
      1 :/ 94,
      [120 : 128] :/ 6
    };
    m.sum() with (32'(item)) == 4096;
  }
endclass

// Of two runs of many values each, by the odds of how many each holds, of a sum too large to
// draw exactly
class RunsCounted;
  rand bit [7:0] v[256];
  constraint c {
    foreach (v[i])
    v[i] dist {
      [0 : 9] := 1,
      [15 : 24] := 3
    };
    v.sum() with (32'(item)) == 4096;
  }
endclass

// Of two runs, the one of 6000 to 6009 holding ten values in any sum making up the total, by
// the odds of the values of each and their order
class RunsSplit;
  rand bit [15:0] v[20];
  constraint c {
    foreach (v[i])
    v[i] dist {
      [0 : 4] := 1,
      [6000 : 6009] := 1
    };
    v.sum() with (32'(item)) == 60030;
  }
endclass

// Of two runs, the first of two pieces of weights apart holding half the values, the other of
// one value, by the odds of the values of each piece
class RunsWeighted;
  rand bit [15:0] v[64];
  constraint c {
    foreach (v[i])
    v[i] dist {
      [0 : 4] := 1,
      [5 : 9] := 3,
      6000 := 1
    };
    v.sum() with (32'(item)) == 192144;
  }
endclass

// Of two runs, of few values of many ways each: solved as before, as a solve of so few is quicker
class FewWide;
  rand bit [31:0] v[8];
  constraint c {
    foreach (v[i])
    v[i] dist {
      0 :/ 50,
      [100 : 116608] :/ 50
    };
    v.sum() with (32'(item)) == 400000;
  }
endclass

// Of three runs apart: solved as before
class ThreeRuns;
  rand bit [15:0] t[12];
  constraint c {
    foreach (t[i])
    t[i] dist {
      1 :/ 1,
      [30000 : 30001] :/ 1,
      [60000 : 60001] :/ 1
    };
    t.sum() with (32'(item)) == 90010;
  }
endclass

// Of two runs too wide to count the ways of: solved as before
class WideRuns;
  rand bit [17:0] w[40];
  constraint c {
    foreach (w[i])
    w[i] dist {
      [0 : 59999] :/ 1,
      [100000 : 159999] :/ 1
    };
    w.sum() with (32'(item)) == 139000;
  }
endclass

// Of two runs, of weights not each element's alike: solved as before
class HeteroRuns;
  rand bit [15:0] h[20];
  constraint c {
    foreach (h[i])
    h[i] dist {
      1 :/ 50,
      [60000 : 65535] :/ (i == 0 ? 10 : 50)
    };
    h.sum() with (32'(item)) == 60019;
  }
endclass

// Of two runs, of a sum within a gap, which nothing makes up: fails
class GapRuns;
  rand bit [16:0] g[20];
  constraint c {
    foreach (g[i])
    g[i] dist {
      [3000 : 3009] :/ 1,
      [60000 : 60009] :/ 1
    };
    g.sum() with (32'(item)) == 117500;
  }
endclass

// Of two runs, of a sum below the least: fails
class BelowRuns;
  rand bit [15:0] b[20];
  constraint c {
    foreach (b[i])
    b[i] dist {
      [3000 : 3009] :/ 1,
      [60000 : 60009] :/ 1
    };
    b.sum() with (32'(item)) == 55000;
  }
endclass

// A sum equal to a variable not random
class StateTotal;
  int total = 30;
  rand bit [3:0] s[6];
  constraint c {
    foreach (s[i]) s[i] < 4'd10;
    s.sum() with (int'(item)) == total;
  }
endclass

// Elements of a range and of no dist, summing to a constant
class Ranged;
  rand bit [15:0] x[64];
  constraint c {
    foreach (x[i]) x[i] inside {[1 : 8]};
    x.sum() with (32'(item)) == 300;
  }
endclass

// Of a sum too large to draw exactly, weights against a sum near its most, which elements
// drawn alone fall short of
class LargeAgainst;
  rand bit [7:0] w[256];
  constraint c {
    foreach (w[i])
    w[i] dist {
      [0 : 15] :/ 9,
      [16 : 31] :/ 1
    };
    w.sum() with (32'(item)) == 7000;
  }
endclass

// Elements of a soft dist, of a sum not drawn before the solve: solved as before
class SoftSum;
  rand bit [7:0] s[8];
  constraint c {
    foreach (s[i])
    soft s[i] dist {
      [0 : 9] :/ 1,
      [10 : 19] :/ 1
    };
    s.sum() with (16'(item)) == 16'd100;
  }
endclass

typedef int unsigned u32_t;

// Signed elements of a dist, some negative, of an unsigned sum: solved as before, as the sum
// adds the values extended by sign
class SignedSum;
  rand byte a[4];
  constraint c {
    a.sum() with (u32_t'(item)) == 32'd10;
    foreach (a[i])
    a[i] dist {
      [-2 : 1] :/ 1,
      [2 : 5] :/ 1
    };
  }
endclass

// Elements of a range of the branch a state variable selects in each iteration, summing to a
// constant: drawn by the ranges of the branch taken, each call
class Guarded;
  int mode;
  rand bit [15:0] x[16];
  constraint c {
    foreach (x[i]) {if (mode == 0) {x[i] inside {[1 : 8]};} else {x[i] inside {[5 : 20]};}}
    x.sum() with (32'(item)) == 100;
  }
endclass

class ModeHolder;
  int mode;
endclass

// Elements of a branch a condition selects that is not known before the solve: of a random
// variable, of a member through a handle, or of the iteration; and of one of an element, known
class GuardedOff;
  rand bit [3:0] sel;
  ModeHolder h = new;
  int modes[2];
  rand bit [15:0] a[8];
  rand bit [15:0] b[8];
  rand bit [15:0] c[8];
  rand bit [15:0] d[8];
  constraint k {
    foreach (a[i]) {if (sel == 0) {a[i] inside {[1 : 8]};} else {a[i] inside {[1 : 9]};}}
    a.sum() with (32'(item)) == 40;
    foreach (b[i]) if (h.mode == 0) b[i] inside {[1 : 8]};
    b.sum() with (32'(item)) == 40;
    foreach (c[i]) if (i < 4) c[i] inside {[1 : 8]};
    c.sum() with (32'(item)) == 40;
    foreach (d[i]) if (modes[1] == 0) d[i] inside {[1 : 8]};
    d.sum() with (32'(item)) == 40;
  }
endclass

// Elements of a branch a condition through a null handle selects, which fails randomize()
class GuardedNull;
  ModeHolder h;
  rand bit [15:0] n[8];
  constraint k {
    foreach (n[i]) if (h.mode == 0) n[i] inside {[1 : 8]};
    n.sum() with (32'(item)) == 40;
  }
endclass

module t;
  // Read by a class of the module, as a parameter, not a constant
  localparam int MIXED_TOTAL = 320;

  // Elements of a dist, of the branch a state variable selects, summing to a constant
  class Mixed;
    rand bit [15:0] v[16];
    string mode = "mixed";
    constraint c {
      foreach (v[i]) {
        if (mode == "small") {
          v[i] inside {[1 : 31]};
        } else {
          v[i] dist {
            [1 : 16] :/ 10,
            [17 : 111] :/ 60,
            [112 : 128] :/ 30
          };
        }
      }
      v.sum() with (32'(item)) == MIXED_TOTAL;
    }
  endclass


  // The odds the tests check against, as methods, not inlined and unrolled at each call
  class Odds;
    // Of n elements each of lo to hi summing to total, the odds of one being v
    static function real rangeOdds(int lo, int hi, int n, int total, int v);
      real ways[0:16][0:127];
      foreach (ways[k, t]) ways[k][t] = k == 0 && t == 0 ? 1.0 : 0.0;
      for (int k = 1; k < n; ++k) begin
        for (int t = 0; t <= total; ++t) begin
          for (int x = lo; x <= hi && x <= t; ++x) ways[k][t] += ways[k-1][t-x];
        end
      end
      begin
        automatic real all = 0.0;
        for (int x = lo; x <= hi && x <= total; ++x) all += ways[n-1][total-x];
        return v > total ? 0.0 : ways[n-1][total-v] / all;
      end
    endfunction
    // Of RunsCounted, of how many values the second run holds, k, of odds of each C(256, k) *
    // 3^k * the ways of 256 values of 0 to 9 making up the excess 4096 - 15 * k: the mean and
    // the standard deviation
    static function void runsCounted(output real mean, output real sd);
      real ways[0:2304];
      real more[0:2304];
      real logOdds[0:256];
      real top = -1.0e300;
      real all = 0.0;
      mean = 0.0;
      sd = 0.0;
      foreach (ways[e]) ways[e] = e == 0 ? 1.0 : 0.0;
      for (int n = 1; n <= 256; ++n) begin
        foreach (more[e]) begin
          more[e] = 0.0;
          for (int x = 0; x <= 9 && x <= e; ++x) more[e] += ways[e-x];
        end
        // Scaled alike, as only the ratios of the ways count
        foreach (ways[e]) ways[e] = more[e] / 10.0;
      end
      for (int k = 0; k <= 256; ++k) begin
        logOdds[k] = -1.0e300;
        if (4096 - 15 * k >= 0 && 4096 - 15 * k <= 2304 && ways[4096-15*k] > 0) begin
          logOdds[k] = $ln(ways[4096-15*k]) + k * $ln(3.0);
          for (int i = 0; i < k; ++i) logOdds[k] += $ln(real'(256 - i)) - $ln(real'(i + 1));
        end
        if (logOdds[k] > top) top = logOdds[k];
      end
      for (int k = 0; k <= 256; ++k) begin
        all += $exp(logOdds[k] - top);
        mean += k * $exp(logOdds[k] - top);
      end
      mean /= all;
      for (int k = 0; k <= 256; ++k) sd += (k - mean) ** 2 * $exp(logOdds[k] - top);
      sd = $sqrt(sd / all);
    endfunction
    // Of RunsSplit, of the odds of each split of the excess of 30 between the runs of count
    // values each, ten, the mean of the first run's values
    static function real runsSplitLow(int count);
      real lowWays[0:40];  // Of ten values of 0 to 4, of each sum
      real highWays[0:90];  // Of ten values of 0 to 9
      real more[0:90];
      real all = 0.0;
      real lowMean = 0.0;
      foreach (lowWays[e]) lowWays[e] = e == 0 ? 1.0 : 0.0;
      foreach (highWays[e]) highWays[e] = e == 0 ? 1.0 : 0.0;
      for (int n = 0; n < count; ++n) begin
        foreach (more[e]) begin
          more[e] = 0.0;
          for (int x = 0; x <= 4 && x <= e && e <= 40; ++x) more[e] += lowWays[e-x];
        end
        foreach (lowWays[e]) lowWays[e] = more[e];
        foreach (more[e]) begin
          more[e] = 0.0;
          for (int x = 0; x <= 9 && x <= e; ++x) more[e] += highWays[e-x];
        end
        highWays = more;
      end
      for (int low = 0; low <= 30; ++low) begin
        all += lowWays[low] * highWays[30-low];
        lowMean += low * lowWays[low] * highWays[30-low];
      end
      return lowMean / (count * all);
    endfunction
    // Of RunsWeighted, of how many of the first run's count values making up excess, 32 and
    // 144, are of the heavier piece, of the odds of each value, of its weight and the ways of the
    // rest: the mean and the standard deviation
    static function void runsWeighted(int count, int excess, output real mean,
                                      output real deviation);
      real ways[0:32][0:144];  // Of n values of the first run, of each sum
      real one = 0.0;  // Of a value, the odds it is of the heavier piece
      real two = 0.0;  // Of two values, both
      for (int n = 0; n <= count; ++n) begin
        for (int e = 0; e <= excess; ++e) begin
          ways[n][e] = n == 0 && e == 0 ? 1.0 : 0.0;
          for (int x = 0; n > 0 && x <= 9 && x <= e; ++x) begin
            ways[n][e] += (x < 5 ? 1.0 : 3.0) * ways[n-1][e-x];
          end
        end
      end
      for (int x = 5; x <= 9; ++x) begin
        one += 3.0 * ways[count-1][excess-x] / ways[count][excess];
        for (int y = 5; y <= 9; ++y) begin
          two += 9.0 * ways[count-2][excess-x-y] / ways[count][excess];
        end
      end
      mean = count * one;
      deviation = $sqrt(mean + count * (count - 1) * two - mean ** 2);
    endfunction
  endclass

  // Of a value of Mixed's dist, its weight
  function automatic real weight(int v);
    if (v < 1 || v > 128) return 0.0;
    if (v <= 16) return 10.0 / 16;
    if (v <= 111) return 60.0 / 95;
    return 30.0 / 17;
  endfunction

  initial begin
    // Test: of all solutions, each the more likely the larger the product of its elements'
    // weights, the odds of an element in each item of the dist
    automatic Mixed m = new;
    automatic Related r = new;
    automatic StateTotal st = new;
    automatic Apart ap = new;
    automatic ApartWide aw = new;
    automatic Large lg = new;
    automatic Against ag = new;
    automatic Tight tg = new;
    automatic Beside bs = new;
    automatic Ranged rg = new;
    automatic LargeAgainst la = new;
    automatic SoftSum ss = new;
    automatic SignedSum sg = new;
    automatic MaxMode mm = new;
    automatic ThreeRuns tr = new;
    automatic WideRuns wr = new;
    automatic BelowRuns br = new;
    automatic HeteroRuns hr = new;
    automatic GapRuns gr = new;
    automatic RunsCounted rc = new;
    automatic RunsSplit rs = new;
    automatic RunsWeighted rw = new;
    automatic FewWide fw = new;
    automatic Guarded gd = new;
    automatic GuardedOff go = new;
    automatic GuardedNull gn = new;
    automatic int randomize_result;
    automatic real ways[0:320];  // Of 15 elements, the weight of all ways of making up each sum
    automatic real next[0:320];
    automatic real expected[3];
    automatic real all = 0;
    automatic int counts[3];
    automatic real chi2 = 0;
    foreach (ways[s]) ways[s] = s == 0 ? 1.0 : 0.0;
    for (int k = 0; k < 15; ++k) begin
      foreach (next[s]) begin
        next[s] = 0;
        for (int v = 1; v <= 128 && v <= s; ++v) next[s] += ways[s-v] * weight(v);
      end
      ways = next;
    end
    for (int v = 1; v <= 128; ++v) begin
      automatic real p = weight(v) * ways[320-v];
      expected[v <= 16 ? 0 : v <= 111 ? 1 : 2] += p;
      all += p;
    end
    for (int call = 0; call < 40; ++call) begin
      automatic int sum = 0;
      randomize_result = m.randomize();
      `checkd(randomize_result, 1);
      foreach (m.v[i]) begin
        if (m.v[i] < 1 || m.v[i] > 128) `stop;
        sum += int'(m.v[i]);
        ++counts[m.v[i] <= 16 ? 0 : m.v[i] <= 111 ? 1 : 2];
      end
      `checkd(sum, 320);
    end
    // Pooled over the items of the dist, those of few draws together
    begin
      automatic real e0 = 40 * 16 * expected[0] / all;
      automatic real e12 = 40 * 16 * (expected[1] + expected[2]) / all;
      chi2 = (counts[0] - e0) ** 2 / e0 + (counts[1] + counts[2] - e12) ** 2 / e12;
    end
    // Of chi-squared of 1 degree of freedom, a value exceeded with a chance below 1e-6
    if (chi2 > 24.0) begin
      $write("%%Error: %s:%0d: counts=%0d,%0d,%0d chi2=%f\n", `__FILE__, `__LINE__, counts[0],
             counts[1], counts[2], chi2);
      `stop;
    end
    // Test: weights against the sum, the odds of an element of 19, of 18, and of less
    begin
      automatic real rest[0:300];  // Of 15 elements, as ways above
      automatic real odds[3];
      automatic int seen[3];
      foreach (rest[s]) rest[s] = s == 0 ? 1.0 : 0.0;
      for (int k = 0; k < 15; ++k) begin
        foreach (next[s]) next[s] = 0;
        foreach (rest[s]) begin
          for (int v = 0; v <= 19 && v <= s; ++v) next[s] += rest[s-v] * (v < 10 ? 100.0 : 0.1);
        end
        foreach (rest[s]) rest[s] = next[s];
      end
      for (int v = 0; v <= 19; ++v)
      odds[v == 19 ? 0 : v == 18 ? 1 : 2] += rest[300-v] * (v < 10 ? 100.0 : 0.1);
      for (int call = 0; call < 40; ++call) begin
        automatic int sum = 0;
        randomize_result = ag.randomize();
        `checkd(randomize_result, 1);
        foreach (ag.z[i]) begin
          if (ag.z[i] > 19) `stop;
          sum += int'(ag.z[i]);
          ++seen[ag.z[i] == 19 ? 0 : ag.z[i] == 18 ? 1 : 2];
        end
        `checkd(sum, 300);
      end
      chi2 = 0;
      foreach (seen[k]) begin
        automatic real e = 40 * 16 * odds[k] / (odds[0] + odds[1] + odds[2]);
        chi2 += (seen[k] - e) ** 2 / e;
      end
      // Of chi-squared of 2 degrees of freedom, a value exceeded with a chance below 1e-6
      if (chi2 > 27.6) begin
        $write("%%Error: %s:%0d: seen=%0d,%0d,%0d chi2=%f\n", `__FILE__, `__LINE__, seen[0],
               seen[1], seen[2], chi2);
        `stop;
      end
    end
    // Test: many elements against a tight sum, the odds of an element of each of 8 to 10, and
    // of 1 to 7, by the logarithms of the weights of the ways
    begin
      automatic real logWays[0:1200];  // Of 127 elements, of each sum
      automatic real logNext[0:1200];
      automatic real odds[4];  // Of 1 to 7, then of each of 8 to 10
      automatic real all = 0;
      automatic real most;
      automatic int seen[4];
      foreach (logWays[s]) logWays[s] = s == 0 ? 0.0 : -1.0e300;
      for (int k = 0; k < 127; ++k) begin
        foreach (logNext[s]) begin
          automatic real top = -1.0e300;
          automatic real sum = 0;
          for (int v = 1; v <= 10 && v <= s; ++v) begin
            automatic real term = logWays[s-v] + (v > 5 ? 0.0 : $ln(1000.0));
            if (term > top) top = term;
          end
          for (int v = 1; v <= 10 && v <= s; ++v) begin
            sum += $exp(logWays[s-v] + (v > 5 ? 0.0 : $ln(1000.0)) - top);
          end
          logNext[s] = top <= -1.0e299 ? -1.0e300 : top + $ln(sum);
        end
        logWays = logNext;
      end
      most = -1.0e300;
      for (int v = 1; v <= 10; ++v) begin
        if (logWays[1200-v] + (v > 5 ? 0.0 : $ln(1000.0)) > most) begin
          most = logWays[1200-v] + (v > 5 ? 0.0 : $ln(1000.0));
        end
      end
      for (int v = 1; v <= 10; ++v) begin
        automatic real p = $exp(logWays[1200-v] + (v > 5 ? 0.0 : $ln(1000.0)) - most);
        all += p;
        odds[v > 7 ? v - 7 : 0] += p;
      end
      for (int call = 0; call < 10; ++call) begin
        automatic int sum = 0;
        randomize_result = tg.randomize();
        `checkd(randomize_result, 1);
        foreach (tg.u[i]) begin
          if (tg.u[i] < 1 || tg.u[i] > 10) `stop;
          sum += int'(tg.u[i]);
          ++seen[tg.u[i] > 7 ? tg.u[i] - 7 : 0];
        end
        `checkd(sum, 1200);
      end
      chi2 = 0;
      foreach (seen[k]) begin
        automatic real e = 10 * 128 * odds[k] / all;
        chi2 += (seen[k] - e) ** 2 / e;
      end
      // Of chi-squared of 3 degrees of freedom, a value exceeded with a chance below 1e-6
      if (chi2 > 30.7) begin
        $write("%%Error: %s:%0d: seen=%0d,%0d,%0d,%0d chi2=%f\n", `__FILE__, `__LINE__, seen[0],
               seen[1], seen[2], seen[3], chi2);
        `stop;
      end
    end
    // Test: a sum too large to draw exactly, by the odds of an element in each item
    begin
      automatic real rest[0:20000];  // Of 63 elements, as ways above
      automatic real prefix[0:20001];
      automatic real low = 0;
      automatic real high = 0;
      automatic int lows = 0;
      foreach (rest[s]) rest[s] = s == 0 ? 1.0 : 0.0;
      for (int k = 0; k < 63; ++k) begin
        automatic real most = 0;
        prefix[0] = 0;
        foreach (rest[s]) prefix[s+1] = prefix[s] + rest[s];
        foreach (rest[s]) begin
          rest[s] = (prefix[s+1] - prefix[s < 255 ? 0 : s - 255]) / 256.0;
          if (s >= 256) rest[s] += (prefix[s-255] - prefix[s < 1023 ? 0 : s - 1023]) * 3.0 / 768;
          if (rest[s] > most) most = rest[s];
        end
        foreach (rest[s]) rest[s] /= most;
      end
      for (int v = 0; v < 1024; ++v) begin
        if (v < 256) low += rest[20000-v] / 256.0;
        else high += rest[20000-v] * 3.0 / 768;
      end
      for (int call = 0; call < 20; ++call) begin
        automatic int sum = 0;
        randomize_result = lg.randomize();
        `checkd(randomize_result, 1);
        foreach (lg.c[i]) begin
          if (lg.c[i] > 1023) `stop;
          sum += int'(lg.c[i]);
          lows += int'(lg.c[i] < 256);
        end
        `checkd(sum, 20000);
      end
      begin
        automatic real e0 = 20 * 64 * low / (low + high);
        automatic real e1 = 20 * 64 - e0;
        chi2 = (lows - e0) ** 2 / e0 + (20 * 64 - lows - e1) ** 2 / e1;
      end
      if (chi2 > 24.0) begin
        $write("%%Error: %s:%0d: lows=%0d chi2=%f\n", `__FILE__, `__LINE__, lows, chi2);
        `stop;
      end
    end
    // Test: the selected branch's constraints hold without dist
    m.mode = "small";
    randomize_result = m.randomize();
    `checkd(randomize_result, 1);
    foreach (m.v[i]) if (m.v[i] < 1 || m.v[i] > 31) `stop;
    // Test: a constraint between elements holds
    for (int call = 0; call < 10; ++call) begin
      automatic int sum = 0;
      randomize_result = r.randomize();
      `checkd(randomize_result, 1);
      foreach (r.f[i]) begin
        if (r.f[i] > 19) `stop;
        sum += int'(r.f[i]);
      end
      `checkd(sum, 80);
      `checkd(r.f[0], r.f[1] + 8'd1);
    end
    // Test: a dist of values apart
    for (int call = 0; call < 4; ++call) begin
      automatic int sum = 0;
      automatic int bigs = 0;
      randomize_result = ap.randomize();
      `checkd(randomize_result, 1);
      foreach (ap.g[i]) begin
        if (ap.g[i] != 1 && (ap.g[i] < 120 || ap.g[i] > 128)) `stop;
        sum += int'(ap.g[i]);
        bigs += int'(ap.g[i] > 1);
      end
      `checkd(sum, 250);
      `checkd(bigs, 2);
    end
    // Test: of runs apart, too large to draw exactly
    begin
      automatic int bigs = 0;
      automatic int sum = 0;
      randomize_result = aw.randomize();
      `checkd(randomize_result, 1);
      foreach (aw.a[i]) begin
        if (aw.a[i] != 1 && aw.a[i] < 60000) `stop;
        sum += int'(aw.a[i]);
        bigs += int'(aw.a[i] > 1);
      end
      `checkd(sum, 60019);
      `checkd(bigs, 1);
    end
    // Test: beside a sum drawn before, a variable still spread
    begin
      automatic bit seenO[200];
      automatic int distinct = 0;
      for (int call = 0; call < 40; ++call) begin
        automatic int sum = 0;
        randomize_result = bs.randomize();
        `checkd(randomize_result, 1);
        foreach (bs.s[i]) sum += int'(bs.s[i]);
        `checkd(sum, 90);
        if (bs.o >= 8'd200) `stop;
        seenO[bs.o] = 1'b1;
      end
      foreach (seenO[v]) distinct += int'(seenO[v]);
      // Of 40 uniform draws of 200 values, about 36 distinct, at least 20 but with a chance
      // below 1e-6
      if (distinct < 20) begin
        $write("%%Error: %s:%0d: distinct=%0d\n", `__FILE__, `__LINE__, distinct);
        `stop;
      end
    end
    // Test: of two runs apart, the odds of an element of 1 and of each of 120 to 128: of k of
    // 128 elements and the rest 1, their sum 3584 - 119 * k over 120 each, of the ways of
    // making up each excess of k values of 0 to 8
    begin
      automatic real logComp[0:31][0:248];
      automatic real odds[10];  // Of 1, then of each of 120 to 128
      automatic real logOdds[29:30];
      automatic real most = -1.0e300;
      automatic real all = 0;
      automatic int seen[10];
      foreach (logComp[k, e]) logComp[k][e] = k == 0 && e == 0 ? 0.0 : -1.0e300;
      for (int k = 1; k <= 31; ++k) begin
        for (int e = 0; e <= 248; ++e) begin
          automatic real top = -1.0e300;
          automatic real sum = 0;
          for (int x = 0; x <= 8 && x <= e; ++x) begin
            if (logComp[k-1][e-x] > top) top = logComp[k-1][e-x];
          end
          if (top <= -1.0e299) continue;
          for (int x = 0; x <= 8 && x <= e; ++x) sum += $exp(logComp[k-1][e-x] - top);
          logComp[k][e] = top + $ln(sum);
        end
      end
      // Only 29 or 30 of the values over 1 make up the sum
      for (int k = 29; k <= 30; ++k) begin
        automatic real logChoose = 0;
        for (int i = 0; i < k; ++i) logChoose += $ln(real'(512 - i) / real'(i + 1));
        logOdds[k] = logChoose + (512 - k) * $ln(94.0) + k * $ln(6.0 / 9.0) +
            logComp[k][3584-119*k];
        if (logOdds[k] > most) most = logOdds[k];
      end
      for (int k = 29; k <= 30; ++k) begin
        automatic real p = $exp(logOdds[k] - most);
        automatic int excess = 3584 - 119 * k;
        odds[0] += p * (512 - k) / 512.0;
        for (int j = 0; j <= 8 && j <= excess; ++j) begin
          odds[1+j] += p * k / 512.0 * $exp(logComp[k-1][excess-j] - logComp[k][excess]);
        end
        all += p;
      end
      for (int call = 0; call < 10; ++call) begin
        automatic int sum = 0;
        randomize_result = mm.randomize();
        `checkd(randomize_result, 1);
        foreach (mm.m[i]) begin
          if (mm.m[i] != 1 && (mm.m[i] < 120 || mm.m[i] > 128)) `stop;
          sum += int'(mm.m[i]);
          ++seen[mm.m[i] == 1 ? 0 : mm.m[i] - 119];
        end
        `checkd(sum, 4096);
      end
      chi2 = 0;
      foreach (seen[k]) begin
        automatic real e = 10 * 512 * odds[k] / all;
        chi2 += (seen[k] - e) ** 2 / e;
      end
      // Of chi-squared of 9 degrees of freedom, a value exceeded with a chance below 1e-6
      if (chi2 > 42.7) begin
        $write("%%Error: %s:%0d: chi2=%f\n", `__FILE__, `__LINE__, chi2);
        `stop;
      end
    end
    // Test: of two runs of many values each, how many the second holds, k, of odds of each
    // C(256, k) * 3^k * the ways of 256 values of 0 to 9 making up the excess 4096 - 15 * k:
    // each within 6 standard deviations of the mean, and their mean within 5 of the mean's
    begin
      automatic real mean;
      automatic real sd;
      automatic real seenMean = 0.0;
      Odds::runsCounted(mean, sd);
      for (int call = 0; call < 16; ++call) begin
        automatic int k = 0;
        automatic int sum = 0;
        randomize_result = rc.randomize();
        `checkd(randomize_result, 1);
        foreach (rc.v[i]) begin
          if (rc.v[i] > 24 || (rc.v[i] > 9 && rc.v[i] < 15)) `stop;
          sum += int'(rc.v[i]);
          k += int'(rc.v[i] >= 15);
        end
        `checkd(sum, 4096);
        if ((k - mean) ** 2 > 36 * sd ** 2) begin
          $write("%%Error: %s:%0d: k=%0d mean=%f sd=%f\n", `__FILE__, `__LINE__, k, mean, sd);
          `stop;
        end
        seenMean += k / 16.0;
      end
      if ((seenMean - mean) ** 2 > 25 * sd ** 2 / 16) begin
        $write("%%Error: %s:%0d: mean=%f of %f\n", `__FILE__, `__LINE__, seenMean, mean);
        `stop;
      end
    end
    // Test: of two runs holding ten values each in any sum, their excess of 30 over their
    // least split by the ways of each making up its part: the mean of the first run's values,
    // of the odds of each split; that of the first value of the second run alike that of all
    // its values; and of the first ten values, five of the second run, all within 5 standard
    // deviations
    begin
      automatic real lowMean = Odds::runsSplitLow(10);
      automatic real lowSum = 0.0;
      automatic real lowSquares = 0.0;
      automatic real highSum = 0.0;
      automatic real highSquares = 0.0;
      automatic real firstSum = 0.0;
      automatic int front = 0;
      for (int call = 0; call < 64; ++call) begin
        automatic int sum = 0;
        automatic bit first = 1;
        randomize_result = rs.randomize();
        `checkd(randomize_result, 1);
        foreach (rs.v[i]) begin
          automatic int value = int'(rs.v[i]);
          sum += value;
          if (value < 6000) begin
            if (value > 4) `stop;
            lowSum += value;
            lowSquares += value * value;
          end
          else begin
            if (value > 6009) `stop;
            highSum += value - 6000;
            highSquares += (value - 6000) ** 2;
            if (first) firstSum += value - 6000;
            first = 0;
            front += int'(i < 10);
          end
        end
        `checkd(sum, 60030);
      end
      begin
        automatic real lowSd = $sqrt(lowSquares / 640 - (lowSum / 640) ** 2);
        automatic real highSd = $sqrt(highSquares / 640 - (highSum / 640) ** 2);
        if ((lowSum / 640 - lowMean) ** 2 > 25 * lowSd ** 2 / 640) begin
          $write("%%Error: %s:%0d: low mean=%f of %f\n", `__FILE__, `__LINE__, lowSum / 640,
                 lowMean);
          `stop;
        end
        if ((firstSum / 64 - highSum / 640) ** 2 > 25 * highSd ** 2 / 64) begin
          $write("%%Error: %s:%0d: first=%f all=%f\n", `__FILE__, `__LINE__, firstSum / 64,
                 highSum / 640);
          `stop;
        end
        // Of ten drawn of 20 holding ten, a variance of 10 * 0.25 * 10 / 19 a call
        if ((front - 320) ** 2 > 25 * 64 * 2.5 * 10 / 19) begin
          $write("%%Error: %s:%0d: front=%0d\n", `__FILE__, `__LINE__, front);
          `stop;
        end
      end
    end
    // Test: of two runs, the first of pieces of weights 1 and 3 holding 32 values making up 144,
    // of each call how many are of the heavier, their mean within 5 standard deviations of the
    // mean of the odds of each value, of its weight and the ways of the rest
    begin
      automatic real mean;
      automatic real deviation;
      automatic real seen = 0.0;
      Odds::runsWeighted(32, 144, mean, deviation);
      for (int call = 0; call < 64; ++call) begin
        automatic int sum = 0;
        automatic int count = 0;
        randomize_result = rw.randomize();
        `checkd(randomize_result, 1);
        foreach (rw.v[i]) begin
          sum += int'(rw.v[i]);
          if (rw.v[i] > 9 && rw.v[i] != 6000) `stop;
          count += int'(rw.v[i] >= 5 && rw.v[i] <= 9);
        end
        `checkd(sum, 192144);
        seen += count / 64.0;
      end
      if ((seen - mean) ** 2 > 25 * deviation ** 2 / 64) begin
        $write("%%Error: %s:%0d: heavy=%f of %f sd=%f\n", `__FILE__, `__LINE__, seen, mean,
               deviation);
        `stop;
      end
    end
    // Test: of two runs of few values of many ways each, the values hold
    for (int call = 0; call < 4; ++call) begin
      automatic longint sum = 0;
      randomize_result = fw.randomize();
      `checkd(randomize_result, 1);
      foreach (fw.v[i]) begin
        if (fw.v[i] != 0 && (fw.v[i] < 100 || fw.v[i] > 116608)) `stop;
        sum += longint'(fw.v[i]);
      end
      `checkd(sum, 400000);
    end
    // Test: of three runs apart, of two too wide to count, and of weights not alike, the values
    // hold
    begin
      automatic int sum = 0;
      randomize_result = tr.randomize();
      `checkd(randomize_result, 1);
      foreach (tr.t[i]) begin
        if (!(tr.t[i] inside {1, [30000 : 30001], [60000 : 60001]})) `stop;
        sum += int'(tr.t[i]);
      end
      `checkd(sum, 90010);
      sum = 0;
      randomize_result = wr.randomize();
      `checkd(randomize_result, 1);
      foreach (wr.w[i]) begin
        if (wr.w[i] > 59999 && (wr.w[i] < 100000 || wr.w[i] > 159999)) `stop;
        sum += int'(wr.w[i]);
      end
      `checkd(sum, 139000);
      sum = 0;
      randomize_result = hr.randomize();
      `checkd(randomize_result, 1);
      foreach (hr.h[i]) begin
        if (hr.h[i] != 1 && hr.h[i] != 60000) `stop;
        sum += int'(hr.h[i]);
      end
      `checkd(sum, 60019);
      // Test: of a sum below the least, or within a gap, no values
      randomize_result = br.randomize();
      `checkd(randomize_result, 0);
      randomize_result = gr.randomize();
      `checkd(randomize_result, 0);
    end
    // Test: of a branch a state variable selects in each iteration, changed between calls, the
    // odds of an element of each branch's range: of the first, of each value, of the second, of
    // 5 to 10 and above
    begin
      automatic int seen[2][0:20];
      for (int call = 0; call < 200; ++call) begin
        automatic int sum = 0;
        gd.mode = call % 2;
        randomize_result = gd.randomize();
        `checkd(randomize_result, 1);
        foreach (gd.x[i]) begin
          if (gd.mode == 0 ? gd.x[i] < 1 || gd.x[i] > 8 : gd.x[i] < 5 || gd.x[i] > 20) `stop;
          sum += int'(gd.x[i]);
          ++seen[gd.mode][int'(gd.x[i])];
        end
        `checkd(sum, 100);
      end
      for (int mode = 0; mode < 2; ++mode) begin
        automatic real chi2 = 0.0;
        automatic int lo = mode == 0 ? 1 : 5;
        automatic int slots = mode == 0 ? 8 : 7;
        for (int slot = 0; slot < slots; ++slot) begin
          automatic real expected = 0.0;
          automatic int got = 0;
          // Of the second, the last slot is of 11 and above
          automatic int top = mode == 1 && slot == slots - 1 ? 20 : lo + slot;
          for (int v = lo + slot; v <= top; ++v) begin
            expected += 1600.0 * Odds::rangeOdds(lo, mode == 0 ? 8 : 20, 16, 100, v);
            got += seen[mode][v];
          end
          chi2 += (got - expected) ** 2 / expected;
        end
        // Of 7 and 6 degrees of freedom, at odds of 1e-6
        if (chi2 > (mode == 0 ? 40.5 : 38.3)) begin
          $write("%%Error: %s:%0d: mode=%0d chi2=%f\n", `__FILE__, `__LINE__, mode, chi2);
          `stop;
        end
      end
    end
    // Test: of a branch a condition not known before the solve selects, the values hold, and
    // of the elements the condition on the index leaves free, some over 8, as nearly every
    // solution has, of calls each of a new object
    begin
      automatic int over = 0;
      for (int call = 0; call < 10; ++call) begin
        automatic int sums[4];
        go = new;
        randomize_result = go.randomize();
        `checkd(randomize_result, 1);
        foreach (go.a[i]) begin
          if (go.a[i] < 1 || go.a[i] > (go.sel == 0 ? 8 : 9)) `stop;
          if (go.b[i] < 1 || go.b[i] > 8) `stop;
          if (i < 4 && (go.c[i] < 1 || go.c[i] > 8)) `stop;
          if (go.d[i] < 1 || go.d[i] > 8) `stop;
          over += int'(i >= 4 && go.c[i] > 8);
          sums[0] += int'(go.a[i]);
          sums[1] += int'(go.b[i]);
          sums[2] += int'(go.c[i]);
          sums[3] += int'(go.d[i]);
        end
        foreach (sums[n]) `checkd(sums[n], 40);
      end
      if (over == 0) `stop;
      // Test: of a condition through a null handle, which the solve reads, randomize() fails
      randomize_result = gn.randomize();
      `checkd(randomize_result, 0);
    end
    // Test: a sum equal to a variable not random
    randomize_result = st.randomize();
    `checkd(randomize_result, 1);
    begin
      automatic int sum = 0;
      foreach (st.s[i]) sum += int'(st.s[i]);
      `checkd(sum, 30);
    end
    // Test: elements of a range, of all solutions alike, the odds of an element of each value
    begin
      automatic real rest[0:300];  // Of 63 elements, the ways of making up each sum
      automatic real more[0:300];
      automatic real odds[8];
      automatic real all = 0;
      automatic int seen[8];
      foreach (rest[s]) rest[s] = s == 0 ? 1.0 : 0.0;
      for (int k = 0; k < 63; ++k) begin
        foreach (more[s]) begin
          more[s] = 0;
          for (int v = 1; v <= 8 && v <= s; ++v) more[s] += rest[s-v];
        end
        rest = more;
      end
      for (int v = 1; v <= 8; ++v) begin
        odds[v-1] = rest[300-v];
        all += odds[v-1];
      end
      for (int call = 0; call < 40; ++call) begin
        automatic int sum = 0;
        // Each of a new object, whose sum is drawn before its first solve
        rg = new;
        randomize_result = rg.randomize();
        `checkd(randomize_result, 1);
        foreach (rg.x[i]) begin
          if (rg.x[i] < 1 || rg.x[i] > 8) `stop;
          sum += int'(rg.x[i]);
          ++seen[rg.x[i]-1];
        end
        `checkd(sum, 300);
      end
      chi2 = 0;
      foreach (seen[k]) begin
        automatic real e = 40 * 64 * odds[k] / all;
        chi2 += (seen[k] - e) ** 2 / e;
      end
      // Of chi-squared of 7 degrees of freedom, a value exceeded with a chance below 1e-6
      if (chi2 > 40.5) begin
        $write("%%Error: %s:%0d: seen=%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d chi2=%f\n", `__FILE__,
               `__LINE__, seen[0], seen[1], seen[2], seen[3], seen[4], seen[5], seen[6], seen[7],
               chi2);
        `stop;
      end
    end
    // Test: a sum too large to draw exactly, near its most against the weights, by the odds
    // of an element in each item, counted by how far each element is below 31, whose sum is
    // 256 * 31 - 7000 = 936
    begin
      automatic real rest[0:936];  // Of 255 elements, as ways above
      automatic real prefix[0:937];
      automatic real low = 0;
      automatic real high = 0;
      automatic int lows = 0;
      foreach (rest[s]) rest[s] = s == 0 ? 1.0 : 0.0;
      for (int k = 0; k < 255; ++k) begin
        automatic real most = 0;
        prefix[0] = 0;
        foreach (rest[s]) prefix[s+1] = prefix[s] + rest[s];
        foreach (rest[s]) begin
          // Of 31 - w: of 0 to 15, 1/16 each; of 16 to 31, 9/16 each
          rest[s] = (prefix[s+1] - prefix[s < 15 ? 0 : s - 15]) / 16.0;
          if (s >= 16) rest[s] += (prefix[s-15] - prefix[s < 31 ? 0 : s - 31]) * 9.0 / 16;
          if (rest[s] > most) most = rest[s];
        end
        foreach (rest[s]) rest[s] /= most;
      end
      for (int d = 0; d < 32; ++d) begin
        if (d < 16) high += rest[936-d] / 16.0;
        else low += rest[936-d] * 9.0 / 16;
      end
      for (int call = 0; call < 20; ++call) begin
        automatic int sum = 0;
        randomize_result = la.randomize();
        `checkd(randomize_result, 1);
        foreach (la.w[i]) begin
          if (la.w[i] > 31) `stop;
          sum += int'(la.w[i]);
          lows += int'(la.w[i] < 16);
        end
        `checkd(sum, 7000);
      end
      begin
        automatic real e0 = 20 * 256 * low / (low + high);
        automatic real e1 = 20 * 256 - e0;
        chi2 = (lows - e0) ** 2 / e0 + (20 * 256 - lows - e1) ** 2 / e1;
      end
      if (chi2 > 24.0) begin
        $write("%%Error: %s:%0d: lows=%0d chi2=%f\n", `__FILE__, `__LINE__, lows, chi2);
        `stop;
      end
    end
    // Test: signed elements, some negative, of an unsigned sum, by the odds of a solution of a
    // negative element among the solutions, of the dist's values alike
    begin
      automatic int all = 0;
      automatic int negative = 0;
      automatic int seen = 0;
      automatic real expected;
      for (int x0 = -2; x0 <= 5; ++x0) begin
        for (int x1 = -2; x1 <= 5; ++x1) begin
          for (int x2 = -2; x2 <= 5; ++x2) begin
            automatic int x3 = 10 - x0 - x1 - x2;
            if (x3 >= -2 && x3 <= 5) begin
              ++all;
              negative += int'(x0 < 0 || x1 < 0 || x2 < 0 || x3 < 0);
            end
          end
        end
      end
      for (int call = 0; call < 100; ++call) begin
        automatic int unsigned sum = 0;
        automatic bit anyNegative = 0;
        randomize_result = sg.randomize();
        `checkd(randomize_result, 1);
        foreach (sg.a[i]) begin
          if (sg.a[i] < -2 || sg.a[i] > 5) `stop;
          sum += u32_t'(sg.a[i]);
          anyNegative |= sg.a[i] < 0;
        end
        `checkd(sum, 10);
        seen += int'(anyNegative);
      end
      // Within 5 standard deviations
      expected = 100.0 * negative / all;
      if ((seen - expected) ** 2 > 25 * expected * (1 - real'(negative) / all)) begin
        $write("%%Error: %s:%0d: seen=%0d expected=%f\n", `__FILE__, `__LINE__, seen, expected);
        `stop;
      end
    end
    // Test: a soft dist, which a solution of the sum meets, holds
    for (int call = 0; call < 10; ++call) begin
      automatic int sum = 0;
      randomize_result = ss.randomize();
      `checkd(randomize_result, 1);
      foreach (ss.s[i]) begin
        if (ss.s[i] > 19) `stop;
        sum += int'(ss.s[i]);
      end
      `checkd(sum, 100);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
