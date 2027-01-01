// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv, expv) \
  do if ((gotv) !== (expv)) begin \
    $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); \
    `stop; \
  end while (0)

// A copy of a variable a following loop overwrites is removed from an always_comb that gives the
// same values when run again, so needn't run when that variable changes
module t;
  logic [70:0] d = 71'h5a_12345678_9abcdef0;
  logic [70:0] q = 0;
  logic en = 0;

  // Removed: reads only what it assigned before, and no combinational loop is left
  logic [70:0] g;
  wire [70:0] w;
  assign w = g;
  always_comb begin
    g = w;
    for (int i = 0; i < 71; ++i) g[i] = d[i];
  end
  // Removed: the same with a latch, and a variable read after it is assigned
  logic [70:0] m;
  logic [70:0] tmp;
  logic [70:0] lat;
  always_comb begin
    tmp = ~d;
    m = q;
    for (int i = 0; i < 71; ++i) m[i] = tmp[i];
    if (en) lat = m;
  end
  // Kept: gives another value each time it runs
  logic [70:0] mrandom;
  int unsigned random;
  always_comb begin
    mrandom = q;
    for (int i = 0; i < 71; ++i) mrandom[i] = d[i];
    random = $urandom ^ mrandom[31:0];
  end
  // Kept: reads what the last run wrote
  // verilator lint_off UNOPTFLAT
  logic [70:0] mlast;
  // verilator lint_on UNOPTFLAT
  logic [70:0] last;
  always_comb begin
    last = mlast;
    mlast = q;
    for (int i = 0; i < 71; ++i) mlast[i] = ~d[i];
  end
  // Kept: reads what only some runs assign
  logic [70:0] msome;
  logic [70:0] some;
  logic [70:0] some_was;
  always_comb begin
    msome = q;
    for (int i = 0; i < 71; ++i) msome[i] = d[i];
    if (q[0]) some = d;
    some_was = some;
  end
  // Kept: other processes may write its variables
  logic [70:0] mstar;
  always @* begin
    mstar = q;
    for (int i = 0; i < 71; ++i) mstar[i] = d[i];
  end

  int unsigned random_was;
  initial begin
    #1;
    `checkh(g, d);
    `checkh(m, ~d);
    `checkh(mrandom, d);
    `checkh(mstar, d);
    random_was = random;
    q = 1;
    #1;
    if (random == random_was) `stop;
    `checkh(mlast, ~d);
    `checkh(last, ~d);
    `checkh(some_was, d);
    d = 71'h12_9abcdef0_12345678;
    en = 1;
    #1;
    `checkh(g, d);
    `checkh(w, d);
    `checkh(m, ~d);
    `checkh(lat, ~d);
    `checkh(mstar, d);
    en = 0;
    #1 d = 0;
    #1;
    `checkh(m, '1);
    `checkh(lat, ~71'h12_9abcdef0_12345678);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
