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

class Cls;
  rand bit [3:0] d[];
  rand bit [3:0] q[$];
  rand bit [2:0] p[][];
  rand bit [2:0] f[3][];

  constraint c_d {d.size() dist {1 := 20, 2 := 35, 3 := 35, 8 := 10};}
  constraint c_q {q.size() dist {[1 : 2] :/ 60, 5 := 40};}
  constraint c_p {
    p.size() == 3;
    foreach (p[i]) p[i].size() dist {1 := 20, 2 := 35, 3 := 35, 8 := 10};
  }
  constraint c_f {foreach (f[i]) f[i].size() dist {1 := 20, 2 := 35, 3 := 35, 8 := 10};}
endclass

// Solved with the constraints of a class holding a handle to it
class Held;
  rand bit en;
  rand bit [2:0] h[3][];
  constraint c_h {foreach (h[i]) h[i].size() dist {1 := 20, 2 := 35, 3 := 35, 8 := 10};}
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

  initial begin
    automatic Cls obj = new;
    int dCounts[int], qCounts[int], pCounts[int], fCounts[int];
    real sizeWeights[int];
    real qWeights[int];
    int ok;
    sizeWeights = '{1: 20.0, 2: 35.0, 3: 35.0, 8: 10.0};
    qWeights = '{1: 30.0, 2: 30.0, 5: 40.0};
    repeat (CALLS) begin
      ok = obj.randomize();
      `checkd(ok, 1);
      dCounts[obj.d.size()]++;
      qCounts[obj.q.size()]++;
      `checkd(obj.p.size(), 3);
      foreach (obj.p[i]) pCounts[obj.p[i].size()]++;
      foreach (obj.f[i]) fCounts[obj.f[i].size()]++;
    end
    // 3 degrees of freedom: 30.7; 2: 27.6
    `checkd(dCounts.size(), 4);
    `checkd(chi2(dCounts, sizeWeights, CALLS) < 30.7, 1);
    `checkd(qCounts.size(), 3);
    `checkd(chi2(qCounts, qWeights, CALLS) < 27.6, 1);
    `checkd(pCounts.size(), 4);
    `checkd(chi2(pCounts, sizeWeights, 3 * CALLS) < 30.7, 1);
    `checkd(fCounts.size(), 4);
    `checkd(chi2(fCounts, sizeWeights, 3 * CALLS) < 30.7, 1);
    begin
      automatic Holder holder = new;
      int hCounts[int];
      repeat (CALLS) begin
        ok = holder.randomize();
        `checkd(ok, 1);
        `checkd(holder.en, holder.held.en);
        foreach (holder.held.h[i]) hCounts[holder.held.h[i].size()]++;
      end
      `checkd(hCounts.size(), 4);
      `checkd(chi2(hCounts, sizeWeights, 3 * CALLS) < 30.7, 1);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
