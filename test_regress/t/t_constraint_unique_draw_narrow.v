// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Uniqueness groups of narrow elements, as many as the values their domains allow, whose
// values are drawn as for a group of many bits

// A permutation of 6-bit elements
class Perm;
  rand bit [5:0] w[48];
  constraint c {
    foreach (w[i]) w[i] inside {[0 : 47]};
    unique {w};
  }
endclass

// A group of an array of arrays and an array of one dimension, of every value of their domain
class Mixed;
  rand bit [5:0] v[4][10];
  rand bit [5:0] s[8];
  constraint c {
    foreach (v[i, j]) v[i][j] inside {[0 : 47]};
    foreach (s[i]) s[i] inside {[0 : 47]};
    unique {v, s};
  }
endclass

module t;
  initial begin
    automatic Perm perm = new;
    automatic Mixed mixed = new;
    int ok;
    repeat (100) begin
      automatic bit seen[bit [5:0]];
      ok = perm.randomize();
      `checkd(ok, 1);
      foreach (perm.w[i]) begin
        `checkd(perm.w[i] < 48, 1);
        `checkd(seen.exists(perm.w[i]), 0);
        seen[perm.w[i]] = 1;
      end
    end
    repeat (100) begin
      automatic bit seen[bit [5:0]];
      ok = mixed.randomize();
      `checkd(ok, 1);
      foreach (mixed.v[i, j]) begin
        `checkd(mixed.v[i][j] < 48, 1);
        `checkd(seen.exists(mixed.v[i][j]), 0);
        seen[mixed.v[i][j]] = 1;
      end
      foreach (mixed.s[i]) begin
        `checkd(mixed.s[i] < 48, 1);
        `checkd(seen.exists(mixed.s[i]), 0);
        seen[mixed.s[i]] = 1;
      end
      `checkd(seen.size(), 48);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
