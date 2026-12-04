// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A dist on the size of an array, or on the sizes of the elements of an array of arrays, draws
// the sizes by their weights (IEEE 1800-2023 18.5.3), checked by a chi-square bound of a
// probability of about 1e-6 that a correct draw exceeds

// Sizes 4, 5 (range weighted as a whole), 6, 7 (range weighted by value), 9
`define SIZES dist {[4:5] :/ 2, [6:7] := 2, 9 := 3}

class Cls;
  rand int q[$];
  rand int d[];
  rand int aa[][];
  rand int fa[2][];
  constraint c_q {q.size() `SIZES;}
  constraint c_d {d.size() `SIZES;}
  constraint c_aa {
    aa.size() == 2;
    foreach (aa[i]) aa[i].size() `SIZES;
  }
  constraint c_fa {foreach (fa[i]) fa[i].size() `SIZES;}
endclass

// Of an object solved with its holder, whose constraint reads another member of it
class Held;
  rand bit en;
  rand int h[][];
  constraint c_h {
    h.size() == 3;
    foreach (h[i]) h[i].size() dist {[1 : 2] := 4, 6 := 7, 9 := 2};
  }
endclass

class Holder;
  rand bit en;
  rand Held held;
  constraint c_en {en == held.en;}
  function new();
    held = new;
  endfunction
endclass

module t;

  localparam int CALLS = 400;

  // Chi-square of counts against weights over calls, of each value a count is kept for
  function automatic real chi2(int counts[int], real weights[int], int calls);
    real total = 0;
    real result = 0;
    foreach (weights[v]) total += weights[v];
    foreach (weights[v]) begin
      real expected = calls * weights[v] / total;
      real got = counts.exists(v) ? real'(counts[v]) : 0.0;
      result += (got - expected) * (got - expected) / expected;
    end
    return result;
  endfunction

  // Weights of the sizes 4, 5, 6, 7, 9
  int weight[int] = '{4: 1, 5: 1, 6: 2, 7: 2, 9: 3};
  int count[4][int];
  int total[4];

  task automatic add(int k, int size);
    if (!weight.exists(size)) `stop;
    count[k][size]++;
    total[k]++;
  endtask

  int h_counts[int];
  Holder b;
  real x;

  initial begin
    b = new;
    begin
      automatic Cls obj = new;
      for (int i = 0; i < 900; ++i) begin
        if (obj.randomize() != 1) `stop;
        add(0, obj.q.size());
        add(1, obj.d.size());
        foreach (obj.aa[r]) add(2, obj.aa[r].size());
        foreach (obj.fa[r]) add(3, obj.fa[r].size());
      end
      // Chi-square, 4 degrees of freedom; a correct draw exceeds 33.4 with probability about 1e-6
      for (int k = 0; k < 4; ++k) begin
        real chi, e, o;
        chi = 0;
        foreach (weight[s]) begin
          e = real'(total[k]) * weight[s] / 9.0;
          o = count[k].exists(s) ? count[k][s] : 0;
          chi += (o - e) * (o - e) / e;
        end
        if (chi > 33.4) begin
          $write("%%Error: k=%0d chi=%f\n", k, chi);
          `stop;
        end
      end
    end
    for (int n = 0; n < CALLS; n += 3) begin
      if (b.randomize() == 0) `stop;
      `checkd(b.en, b.held.en);
      `checkd(b.held.h.size(), 3);
      foreach (b.held.h[i]) ++h_counts[b.held.h[i].size()];
    end

    // No other sizes
    `checkd(h_counts.num(), 4);
    x = chi2(h_counts, '{1: 4.0, 2: 4.0, 6: 7.0, 9: 2.0}, 3 * ((CALLS + 2) / 3));
    if (x > 30.7) `stop;

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
