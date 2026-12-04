// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Large uniqueness groups whose elements may take as many values as there are elements, or not
// many more: their values are drawn distinct, each a permutation or selection of the values
// equally likely, unless the other constraints reject the values drawn

// A permutation, of a bound a parameter less one
class Perm #(
    int N = 1024
);
  rand int unsigned w[N];
  constraint c {
    foreach (w[i]) w[i] inside {[0 : N - 1]};
    unique {w};
  }
endclass

// The order of the first four elements of a permutation of 33 values, each of 24 equally likely
class Order;
  rand int unsigned p[33];
  constraint c {
    unique {p};
    foreach (p[i]) p[i] inside {[0 : 32]};
  }
endclass

// Another constraint, rejecting almost every permutation drawn
class Pinned;
  rand int unsigned q[64];
  constraint c {
    unique {q};
    foreach (q[i]) q[i] inside {[0 : 63]};
    q[0] == 3;
    q[63] == 60;
  }
endclass

// A selection of values of several ranges, many more than the elements
class Sparse;
  rand bit [15:0] s[$];
  constraint c {
    unique {s};
    foreach (s[i]) s[i] inside {[100 : 199], [1000 : 1999], 5};
  }
  function new;
    repeat (80) s.push_back(0);
  endfunction
endclass

// A group drawn and one of no domain, solved as before
class Two;
  rand int unsigned d[48];
  rand int unsigned e[40];
  constraint c {
    foreach (d[i]) d[i] inside {[0 : 47]};
    unique {d};
    unique {e};
    foreach (e[i]) e[i] != d[i];
  }
endclass

// A dist of a variable a constraint equates to an element of a large group, so not drawn
class Tied;
  rand bit [15:0] v[64];
  rand bit [15:0] x;
  constraint c {
    unique {v};
    foreach (v[i]) v[i] inside {[0 : 4095]};
    x == v[0];
    x dist {[0 : 3] :/ 40, [4 : 7] :/ 30, [8 : 4095] :/ 30};
  }
endclass

module t;
  // Whether each of n values below n appears once in vals
  function automatic bit isPerm(int unsigned vals[], int n);
    bit seen[] = new[n];
    if (vals.size() != n) return 0;
    foreach (vals[i]) begin
      if (vals[i] >= n || seen[vals[i]]) return 0;
      seen[vals[i]] = 1;
    end
    return 1;
  endfunction

  initial begin
    int ok;
    automatic Perm #(2048) perm = new;
    automatic Order order = new;
    automatic Pinned pinned = new;
    automatic Sparse sparse = new;
    automatic Two two = new;
    automatic Tied tied = new;
    int counts[24];
    int buckets[3];
    real chi2;
    repeat (3) begin
      ok = perm.randomize();
      `checkd(ok, 1);
      `checkd(isPerm(perm.w, 2048), 1);
    end
    // The order of p[0..3] as the index of its permutation, among 480 calls
    repeat (480) begin
      automatic int rank;
      ok = order.randomize();
      `checkd(ok, 1);
      `checkd(isPerm(order.p, 33), 1);
      rank = 0;
      for (int i = 0; i < 4; ++i) begin
        automatic int less = 0;
        for (int j = i + 1; j < 4; ++j) less += order.p[j] < order.p[i];
        rank = rank * (4 - i) + less;
      end
      ++counts[rank];
    end
    chi2 = 0;
    foreach (counts[i]) chi2 += (counts[i] - 20.0) * (counts[i] - 20.0) / 20.0;
    // Below the 0.999 quantile of chi-squared of 23 degrees of freedom
    if (chi2 >= 49.73) begin
      $write("%%Error: chi2 %f of the orders\n", chi2);
      `stop;
    end
    repeat (3) begin
      automatic int unsigned q[];
      ok = pinned.randomize();
      `checkd(ok, 1);
      q = pinned.q;
      `checkd(isPerm(q, 64), 1);
      `checkd(pinned.q[0], 3);
      `checkd(pinned.q[63], 60);
    end
    repeat (3) begin
      automatic bit seen[bit [15:0]];
      ok = sparse.randomize();
      `checkd(ok, 1);
      `checkd(sparse.s.size(), 80);
      foreach (sparse.s[i]) begin
        `checkd(sparse.s[i] inside {[100 : 199], [1000 : 1999], 5}, 1);
        `checkd(seen.exists(sparse.s[i]), 0);
        seen[sparse.s[i]] = 1;
      end
    end
    repeat (3) begin
      automatic int unsigned d[] = new[48];
      automatic bit seen[int unsigned];
      ok = two.randomize();
      `checkd(ok, 1);
      foreach (two.d[i]) d[i] = two.d[i];
      `checkd(isPerm(d, 48), 1);
      foreach (two.e[i]) begin
        `checkd(seen.exists(two.e[i]), 0);
        `checkd(two.e[i] != two.d[i], 1);
        seen[two.e[i]] = 1;
      end
    end
    // The weights of the dist hold: chi-square of its 3 buckets over 200 calls below 13.82,
    // p = 0.001 at 2 degrees of freedom
    repeat (200) begin
      automatic bit seen[int];
      ok = tied.randomize();
      `checkd(ok, 1);
      `checkd(tied.x, tied.v[0]);
      foreach (tied.v[i]) seen[int'(tied.v[i])] = 1;
      `checkd(seen.size(), 64);
      ++buckets[tied.x < 4 ? 0 : tied.x < 8 ? 1 : 2];
    end
    chi2 = (buckets[0] - 80.0) ** 2 / 80.0 + (buckets[1] - 60.0) ** 2 / 60.0
           + (buckets[2] - 60.0) ** 2 / 60.0;
    `checkd(chi2 < 13.82, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
