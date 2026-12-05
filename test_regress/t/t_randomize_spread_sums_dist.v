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

// Of a sum too large to draw exactly, of runs of values apart: solved as before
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
