// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

module t;
  initial begin
    bit[229:0] qw[int]; // Wide values
    bit[229:0] qu[int unsigned];
    bit[229:0] qwv[$];  // Wide values - Value returns
    bit[229:0] w;
    event e;
    chandle c;

    // Map method (IEEE 1800-2023 7.12.5)
    qw = '{1: 100, 2: 200, 3: 300};
    qwv = qw.map(el) with (el / 100);
    qwv = qu.map(el) with (el / 100);

    // A signed index
    w = qw.sum() with (item + 1);

    // A non-integral predicate
    qwv = qu.find() with (e);
    qwv = qu.find_last() with (c);
    qwv = qu.find_first() with (real'(item[3:0]));

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
