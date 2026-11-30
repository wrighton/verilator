// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// No class here has constraints of its own: the 'with' constraints alone decide which arrays
// are sampled natively

class Items;
  rand bit [7:0] q[$];
  rand bit [7:0] u[8];
  rand bit [7:0] x;
endclass

class Pairs;
  rand bit [7:0] p[$];
endclass

class Fails;
  rand bit [7:0] f[$];
endclass

module t;
  initial begin
    automatic Items items = new;
    automatic Pairs pairs = new;
    automatic Fails fails = new;
    int ok;
    int n;
    int seen[256];

    // Elements constrained one at a time, against constants, are sampled natively
    n = 20000;
    repeat (3) begin
      ok = items.randomize() with {
        q.size() == n;
        foreach (q[i]) q[i] inside {[10 : 19]};
        foreach (u[i]) u[i] < 4;
      };
      `checkd(ok, 1);
      `checkd(items.q.size(), n);
      foreach (items.q[i]) begin
        `checkd(items.q[i] inside {[10 : 19]}, 1);
        seen[items.q[i]]++;
      end
      foreach (items.u[i]) `checkd(items.u[i] < 4, 1);
    end
    // Every value of the domain, and about as often
    for (int v = 10; v <= 19; ++v) `checkd(seen[v] > 5000 && seen[v] < 7000, 1);

    // A select at another index keeps the array solved
    repeat (3) begin
      ok = pairs.randomize() with {
        p.size() == 4;
        p[0] < p[1];
        foreach (p[i]) p[i] inside {[1 : 9]};
      };
      `checkd(ok, 1);
      `checkd(pairs.p.size(), 4);
      `checkd(pairs.p[0] < pairs.p[1], 1);
      foreach (pairs.p[i]) `checkd(pairs.p[i] inside {[1 : 9]}, 1);
    end

    // Infeasible: returns 0, leaving the elements
    fails.f = '{1, 2};
    ok = fails.randomize() with {
      f.size() == 2;
      foreach (f[i]) f[i] > 5 && f[i] < 3;
    };
    `checkd(ok, 0);
    `checkd(fails.f.size(), 2);
    `checkd(fails.f[0], 1);
    `checkd(fails.f[1], 2);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
