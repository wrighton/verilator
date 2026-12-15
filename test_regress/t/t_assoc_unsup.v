// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Antmicro
// SPDX-License-Identifier: CC0-1.0

module t;
  class C;
  endclass
  typedef struct {int f;} us_t;
  initial begin
    bit[229:0] qw[int]; // Wide values
    bit[229:0] qu[int unsigned];
    bit[229:0] qwv[$];  // Wide values - Value returns
    bit[229:0] w;
    event e;
    string s;
    chandle c;
    C h;
    us_t us;

    // Map method (IEEE 1800-2023 7.12.5)
    qw = '{1: 100, 2: 200, 3: 300};
    qw = qw.map(el) with (el / 100);
    qu = qu.map(el) with (el / 100);

    // A signed index
    w = qw.sum() with (item + 1);

    // An event predicate
    qwv = qu.find() with (e);
    qwv = qu.find_first() with (e);
    // A signed index and a real, event or otherwise invalid 'with' expression
    qwv = qw.find_first() with (real'(item[3:0]));
    qwv = qw.find() with (e);
    qwv = qw.find() with (s);
    w = qw.sum() with (s);
    qwv = qw.unique() with (c);
    qwv = qw.max() with (c);
    // A signed index, and a reduction assigned to a class handle or an unpacked structure
    h = qw.sum() with (item + 1);
    us = qw.product() with (item + 1);
    // A signed index, and methods not legal on associative arrays
    qw.sort() with (item);
    qw.rsort() with (item);
    qw.reverse() with (item);
    qw.shuffle() with (item);
    // A clause by the name of the implicit ordering one is the user's
    qwv = qw.min(__Vorder) with (__Vorder);
    qwv = qw.min(\__Vorder ) with (\__Vorder );

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
