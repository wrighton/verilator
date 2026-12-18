// DESCRIPTION: Verilator: Verilog Test module
//
// Stepping through an associative array and reading the element stepped to, around changes
// to the array and to the index, and through copies of it
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define checks(gotv,expv) do if ((gotv) != (expv)) begin $write("%%Error: %s:%0d:  got='%s' exp='%s'\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Holder;
  int m[string];
endclass

module t;
  typedef int map_t[string];

  function automatic map_t ret_map(int base);
    map_t r;
    r["p"] = base;
    r["q"] = base + 1;
    return r;
  endfunction

  initial begin
    int m[string];
    int m2[string];
    int big[string];
    int big2[string];
    int s[int];
    string k;
    string order;
    int i;
    int rc;
    Holder h1;
    Holder h2;

    m["a"] = 1;
    m["b"] = 2;
    m["c"] = 3;
    m["d"] = 4;

    // An element added after the one stepped to is the next
    rc = m.first(k);
    `checks(k, "a");
    m["aa"] = 5;
    rc = m.next(k);
    `checks(k, "aa");
    `checkd(m[k], 5);

    // The element stepped to deleted
    rc = m.next(k);
    `checks(k, "b");
    `checkd(m.exists("b"), 1);
    m.delete("b");
    `checkd(m.exists("b"), 0);
    `checkd(m["b"], 0);
    k = "aa";
    rc = m.next(k);
    `checks(k, "c");

    // Another element deleted
    m.delete("aa");
    rc = m.next(k);
    `checks(k, "d");
    rc = m.next(k);
    `checkd(rc, 0);
    `checks(k, "d");

    // An index changed after stepping
    rc = m.first(k);
    k = "c";
    rc = m.next(k);
    `checks(k, "d");
    k = "c";
    rc = m.prev(k);
    `checks(k, "a");

    // Backward
    rc = m.last(k);
    `checks(k, "d");
    rc = m.prev(k);
    `checks(k, "c");
    m.delete("a");
    rc = m.prev(k);
    `checkd(rc, 0);
    `checks(k, "c");

    // Copies are stepped through on their own
    m["a"] = 1;
    rc = m.first(k);
    m2 = m;
    m.delete("a");
    rc = m2.first(k);
    `checks(k, "a");
    rc = m2.next(k);
    `checks(k, "c");
    `checkd(m2[k], 3);
    k = "c";
    rc = m.next(k);
    `checks(k, "d");
    m = m2;
    k = "a";
    `checkd(m.exists(k), 1);
    rc = m.next(k);
    `checks(k, "c");
    m2.delete();
    `checkd(m.exists("c"), 1);
    `checkd(m2.exists("c"), 0);
    rc = m2.next(k);
    `checkd(rc, 0);

    // Another array's elements assigned after stepping
    rc = m.first(k);
    rc = m.next(k);
    `checks(k, "c");
    m2["c"] = 30;
    m = m2;
    `checkd(m.exists("c"), 1);
    `checkd(m[k], 30);
    m = '{"a": 1, "c": 3, "d": 4};

    // An array returned by a function
    m2 = ret_map(7);
    rc = m2.first(k);
    `checks(k, "p");
    rc = m2.next(k);
    `checks(k, "q");
    `checkd(m2[k], 8);
    m2 = ret_map(10);
    `checkd(m2[k], 11);
    k = "p";
    rc = m2.next(k);
    `checks(k, "q");
    `checkd(m2[k], 11);

    // Arrays large enough to keep the element stepped to
    for (i = 0; i < 16; ++i) begin
      big[$sformatf("k%02d", i)] = i;
      big2[$sformatf("k%02d", i)] = 70 + i;
    end
    // Deleting the element stepped to, then reading it and stepping on from the one before
    rc = big.first(k);
    rc = big.next(k);
    rc = big.next(k);
    `checks(k, "k02");
    `checkd(big[k], 2);
    big.delete("k02");
    `checkd(big.exists("k02"), 0);
    `checkd(big["k02"], 0);
    k = "k01";
    rc = big.next(k);
    `checks(k, "k03");
    // Another key of the same length read after stepping
    `checkd(big["k04"], 4);
    `checkd(big.exists("k05"), 1);
    // Clearing the array, then adding the element stepped to again
    big.delete();
    `checkd(big.exists("k03"), 0);
    big["k03"] = 99;
    `checkd(big["k03"], 99);
    // Another array's elements assigned after stepping
    for (i = 0; i < 16; ++i) big[$sformatf("k%02d", i)] = i;
    rc = big.first(k);
    rc = big.next(k);
    big = big2;
    `checkd(big.exists(k), 1);
    `checkd(big[k], 71);
    // An index before the first element, after stepping to the first
    rc = big.first(k);
    `checkd(big.exists("a"), 0);
    `checkd(big["a"], 0);

    // A class object copied
    h1 = new;
    h1.m["x"] = 1;
    h1.m["y"] = 2;
    rc = h1.m.first(k);
    h2 = new h1;
    h1.m.delete("x");
    k = "x";
    `checkd(h2.m.exists(k), 1);
    rc = h2.m.next(k);
    `checks(k, "y");
    `checkd(h1.m.exists("x"), 0);

    // foreach reading each element, deleting and adding some
    order = "";
    foreach (m[j]) begin
      order = {order, j, $sformatf("%0d", m[j])};
      if (j == "c") m.delete("c");
      if (j == "a") m["e"] = 6;
    end
    `checks(order, "a1c3d4e6");
    `checkd(m.exists("c"), 0);

    // Integer keys
    s[1] = 10;
    s[2] = 20;
    s[3] = 30;
    rc = s.first(i);
    `checkd(i, 1);
    rc = s.next(i);
    `checkd(i, 2);
    `checkd(s[i], 20);
    s.delete(2);
    `checkd(s.exists(2), 0);
    i = 1;
    rc = s.next(i);
    `checkd(i, 3);
    rc = s.prev(i);
    `checkd(i, 1);
    `checkd(s[i], 10);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
