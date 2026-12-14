// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkp(gotv,expv_s) do begin string gotv_s; gotv_s = $sformatf("%p", gotv); if ((gotv_s) != (expv_s)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv_s), (expv_s)); `stop; end end while(0);
// verilog_format: on

// Methods returning arrays of values on wildcard associative arrays only warn (IEEE 1800-2023
// 7.8.1), and with the warning disabled work as on other arrays
module t;
  initial begin
    int w[*];
    int q[$];
    w = '{"b": 3, "a": 1, "c": 3};
    q = w.min();
    `checkp(q, "'{'h1}");
    q = w.max() with (-item);
    `checkp(q, "'{'h1}");
    q = w.unique();
    `checkp(q, "'{'h1, 'h3}");
    q = w.find() with (item > 1);
    `checkp(q, "'{'h3, 'h3}");
    q = w.find_first() with (item > 1);
    `checkp(q, "'{'h3}");
    q = w.find_last() with (item < 3);
    `checkp(q, "'{'h1}");
    q = w.map() with (item + 1);
    `checkp(q, "'{'h2, 'h4, 'h4}");
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
