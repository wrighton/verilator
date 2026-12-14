// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

// Ordering methods whose 'with' clause reads only the item.index of an inner clause, and min
// and max of signed wide elements without a 'with' clause, or with a clause without a side
// effect, which need no element indexing
module t;
  int u[1:3];
  int z[1:2] = '{1, 2};
  int q[$];
  int r[$];
  bit signed [94:0] wq[$];
  bit signed [94:0] wd[];
  bit signed [94:0] wr[$];
  int d[];
  initial begin
    u = '{30, 10, 20};
    r = u.min with (z.sum with (item.index) == 3 ? item : -item);
    `checkp(r, "'{'ha}");
    r = u.max with (z.sum with (item.index) == 3 ? item : -item);
    `checkp(r, "'{'h1e}");
    r = u.min(x) with (z.sum(y) with (y.index) == 3 ? x : -x);
    `checkp(r, "'{'ha}");
    q = '{3, 1, 2};
    q.sort with (z.sum with (item.index) == 3 ? item : -item);
    `checkp(q, "'{'h1, 'h2, 'h3}");
    q.rsort(x) with (z.sum(y) with (y.index) == 3 ? x : -x);
    `checkp(q, "'{'h3, 'h2, 'h1}");
    u.sort with (z.sum with (item.index) == 3 ? item : -item);
    `checkp(u, "'{'ha, 'h14, 'h1e}");
    u.rsort with (z.sum with (item.index) == 3 ? item : -item);
    `checkp(u, "'{'h1e, 'h14, 'ha}");
    wq = '{-95'sd3, 95'sd5, -95'sd7};
    wd = '{-95'sd3, 95'sd5, -95'sd7};
    wr = wq.min;
    `checkp(wr, "'{'h7ffffffffffffffffffffff9}");
    wr = wq.max;
    `checkp(wr, "'{'h5}");
    wr = wd.min;
    `checkp(wr, "'{'h7ffffffffffffffffffffff9}");
    wr = wd.max;
    `checkp(wr, "'{'h5}");
    q = '{3, 1, 2};
    r = q.min with (item);
    `checkh(r.size(), 1);
    `checkh(r[0], 1);
    r = q.max(x) with (int'(x));
    `checkh(r[0], 3);
    r = q.min with (item ^ 2);
    `checkh(r[0], 2);
    d = '{-5, 7, 2};
    r = d.min with (item);
    `checkh(r.size(), 1);
    `checkh(r[0], -5);
    r = d.max with (int'(item));
    `checkh(r[0], 7);
    r = d.max with (item ^ 1);
    `checkh(r[0], 7);
    wr = wq.min with (item);
    `checkh(wr.size(), 1);
    `checkh(wr[0], -95'sd7);
    wr = wq.max with (95'(item));
    `checkh(wr[0], 95'sd5);
    wr = wd.max with (item ^ 95'sd1);
    `checkh(wr[0], 95'sd5);
    wr = wd.min with (item);
    `checkh(wr[0], -95'sd7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
