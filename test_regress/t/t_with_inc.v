// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Increments and decrements indexed by the iterator of an array method 'with'

`define checkp(gotv, expv) \
  do if ((gotv) != (expv)) $fatal(1, "%s = %p, expected %p", `"gotv`", gotv, expv); while (0)

module t;
  int q[$] = '{1, 2, 3, 2};
  int counts[int];
  int r[$];
  int e[$];
  int n;
  real ra[2] = '{1.0e-20, 2.5};

  function automatic int ident(int x);
    ++n;
    return x;
  endfunction

  // In a function, so with automatic temporaries
  function automatic int sum_inc(int sq[$]);
    int c[int];
    return sq.sum() with (++c[item] * 2);
  endfunction

  initial begin
    r = q.find_index with (++counts[item] > 1);
    e = '{3};
    `checkp(r, e);
    `checkp(counts[1], 1);
    `checkp(counts[2], 2);
    r = q.find_index with (counts[item]-- > 1);
    e = '{1};
    `checkp(r, e);
    `checkp(counts[2], 0);
    `checkp(counts[3], 0);
    // An index that is not pure is evaluated once
    r = q.find_index with (--counts[ident(item)] == -2);
    e = '{3};
    `checkp(r, e);
    `checkp(n, 4);
    `checkp(counts[2], -2);
    r = q.find_index with (counts[10+item.index%2]++ == 1);
    e = '{2, 3};
    `checkp(r, e);
    `checkp(counts[10], 2);
    // The old value, not the new value less one
    r = e.find_index with (ra[item-2]++ == 1.0e-20);
    e = '{0};
    `checkp(r, e);
    r = e.find_index with (--ra[item+1] == 2.5);
    e = '{0};
    `checkp(r, e);
    `checkp(ra[0], 1.0);
    `checkp(sum_inc(q), 10);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
