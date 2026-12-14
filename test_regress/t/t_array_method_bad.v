// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2023 Antmicro Ltd
// SPDX-License-Identifier: CC0-1.0

module t;
  initial begin
    int q[5];

    q.mex;

    $write("*-* All Finished *-*\n");
    $finish;
  end

  // Reductions without 'with' need integral elements
  typedef struct {int x;} us_t;
  initial begin
    us_t s[2];
    int i;
    i = s.sum();
  end

  // Ordering and unique 'with' expressions need relational operators
  class Cls;
  endclass
  initial begin
    int q[$];
    bit [64:0] w[int];
    int r[$];
    bit [64:0] wr[$];
    bit [64:0] ww[*];
    Cls h;
    chandle c;
    event e;
    r = q.min() with (h);
    r = q.max() with (item == 1 ? h : null);
    q.sort() with (c);
    q.rsort() with (e);
    wr = w.min() with (h);
    wr = w.max() with (item == 1 ? h : null);
    r = q.unique() with (item == 1 ? h : null);
    r = q.unique_index with (c);
    wr = w.unique() with (e);
    r = w.unique_index with (h);
    wr = ww.unique() with (c);
    // Legal
    r = q.min() with (real'(item));
    r = q.max() with ($sformatf("%0d", item));
    wr = w.min() with ($sformatf("%0d", item));
    r = q.unique() with ($sformatf("%0d", item));
    r = w.unique_index with (real'(item));
  end
endmodule
