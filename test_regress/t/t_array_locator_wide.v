// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

module t;

  initial begin
    // Test: locators whose 'with' condition is wider than 64 bits
    begin
      bit [64:0] q[$];
      bit [64:0] d[];
      bit [64:0] f[4];
      bit [64:0] r[$];
      int ri[$];
      q = '{65'h0, 65'h1_0000_0000_0000_0000, 65'h3, 65'h1_0000_0000_0000_0005};
      d = q;
      f = '{65'h0, 65'h1_0000_0000_0000_0000, 65'h3, 65'h1_0000_0000_0000_0005};
      r = q.find(x) with (x & 65'h1_0000_0000_0000_0001);
      `checkh(r.size(), 3);
      ri = q.find_index(x) with (~x);
      `checkh(ri.size(), 4);
      r = d.find_first(x) with (x >> 64);
      `checkh(r[0], 65'h1_0000_0000_0000_0000);
      ri = d.find_first_index(x) with (x >> 64);
      `checkh(ri[0], 1);
      r = f.find_last(x) with (x >> 64);
      `checkh(r[0], 65'h1_0000_0000_0000_0005);
      ri = f.find_last_index(x) with (x >> 64);
      `checkh(ri[0], 3);
      ri = f.find_index(x) with (x & 65'h1_0000_0000_0000_0001);
      `checkh(ri.size(), 3);
    end

    // Test: wide conditions on narrow queue and associative arrays
    begin
      int q[$];
      int a[string];
      int r[$];
      string k[$];
      q = '{0, 1, 2, 3};
      r = q.find(x) with (65'(x) << 64);
      `checkh(r.size(), 2);
      a["a"] = 0;
      a["b"] = 1;
      a["c"] = 2;
      k = a.find_index(x) with (65'(x) << 64);
      `checkh(k.size(), 1);
      `checkh(k[0] == "b", 1'b1);
    end

    // Test: min, max, unique and sorting of a fixed array of wide items
    begin
      bit [64:0] f[0:3];
      bit [64:0] r[$];
      int ri[$];
      f = '{65'h1_0000_0000_0000_0001, 65'h1, 65'h1_0000_0000_0000_0001, 65'h2};
      r = f.min(x) with (x ^ 65'h1_0000_0000_0000_0000);
      `checkh(r[0], 65'h1_0000_0000_0000_0001);
      r = f.max(x) with (x);
      `checkh(r[0], 65'h1_0000_0000_0000_0001);
      r = f.unique(x) with (x);
      `checkh(r.size(), 3);
      ri = f.unique_index(x) with (x >> 64);
      `checkh(ri.size(), 2);
      f.rsort();
      `checkh(f[0], 65'h1_0000_0000_0000_0001);
      `checkh(f[3], 65'h1);
      f.sort(x) with (x ^ 65'h1_0000_0000_0000_0000);
      `checkh(f[3], 65'h2);
      f.rsort(x) with (x);
      `checkh(f[0], 65'h1_0000_0000_0000_0001);
      `checkh(f[3], 65'h1);
    end

    // Test: min and max with on a fixed array of 64-bit items
    begin
      longint f[3];
      longint r[$];
      f = '{64'h1_0000_0000, 2, 3};
      r = f.min(x) with (x);
      `checkh(r[0], 64'h2);
      r = f.max(x) with (x);
      `checkh(r[0], 64'h1_0000_0000);
    end

    $write("*-* All Finished *-*\n");
    $finish;
  end

endmodule
