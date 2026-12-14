// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Methods returning arrays of values on wildcard associative arrays warn, fatal by default
// (IEEE 1800-2023 7.8.1); disabling the warning keeps their existing behaviour
module t;
  class Cls;
  endclass
  initial begin
    int w[*];
    int q[$];
    w = '{"b": 3, "a": 1, "c": 3};
    q = w.min();
    `checkh(q.size(), 1);
    `checkh(q[0], 1);
    q = w.max();
    `checkh(q.size(), 1);
    `checkh(q[0], 3);
    q = w.unique();
    q.sort();
    `checkh(q.size(), 2);
    `checkh(q[0], 1);
    `checkh(q[1], 3);
    q = w.find() with (item > 1);
    `checkh(q.size(), 2);
    `checkh(q[0], 3);
    `checkh(q[1], 3);
    q = w.find_first() with (item > 1);
    `checkh(q.size(), 1);
    `checkh(q[0], 3);
    q = w.find_last() with (item < 3);
    `checkh(q.size(), 1);
    `checkh(q[0], 1);
    q = w.map() with (item + 1);
    q.sort();
    `checkh(q.size(), 3);
    `checkh(q[0], 2);
    `checkh(q[1], 4);
    `checkh(q[2], 4);
    begin
      // Real, class handle, chandle and null 'with' expressions, true unless zero or null
      Cls h;
      chandle c;
      h = new;
      q = w.find() with (real'(item) - 1.0);
      `checkh(q.size(), 2);
      q = w.find() with (item == 1 ? h : null);
      `checkh(q.size(), 1);
      `checkh(q[0], 1);
      q = w.find() with (c);
      `checkh(q.size(), 0);
      q = w.find() with (null);
      `checkh(q.size(), 0);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
