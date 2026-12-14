// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Inline constraints using the arguments of an enclosing array method 'with'

`define checkd(gotv, expv) \
  do if ((gotv) != (expv)) $fatal(1, "%s = %0d, expected %0d", `"gotv`", gotv, expv); while (0)

class K;
  int x;
  function new(int x);
    this.x = x;
  endfunction
endclass

class C;
  rand int v;
  // randomize() of this object in a method
  function int sum_self(int q[$]);
    return q.sum() with (randomize() with {v == item + 1;} == 1 ? v : -1000);
  endfunction
endclass

module t;
  int q[$] = '{1, 2, 3};
  int p[$] = '{1, 2};
  K k;
  K ks[$];
  C c = new;
  int x;
  int s;

  initial begin
    s = q.sum() with (c.randomize() with {v == item;} == 1 ? c.v : -1000);
    `checkd(s, 6);
    s = q.sum() with (c.randomize() with {v == item.index + 100;} == 1 ? c.v : -1000);
    `checkd(s, 303);
    s = q.sum() with (std::randomize(x) with {x == item * 2;} == 1 ? x : -1000);
    `checkd(s, 12);
    // The argument of a 'with' in the constraint is its own
    s = q.sum(e) with (c.randomize() with {v == p.sum() with (item * e);} == 1 ? c.v : -1000);
    `checkd(s, 18);
    for (int i = 0; i < 3; ++i) begin
      k = new(i * 5);
      ks.push_back(k);
    end
    s = ks.sum() with (c.randomize() with {v == item.x;} == 1 ? c.v : -1000);
    `checkd(s, 15);
    `checkd(c.sum_self(q), 9);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
