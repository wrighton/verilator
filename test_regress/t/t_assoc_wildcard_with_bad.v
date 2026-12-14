// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An error within the 'with' clause of a method of a wildcard associative array is the only
// error of the call (IEEE 1800-2023 7.8.1)
module t;
  typedef struct {int f;} st_t;
  initial begin
    int w[*];
    int w2[*];
    int q[$];
    int r;
    string s;
    st_t st;
    // An error, also of a nested call, gives no non-standard warning of the call
    q = w.find() with (q.find().size() != 0);
    q = w.find() with (s.len(2) > 0);
    q = w.find() with (item.foo > 1);
    q = w.find() with (item + st > 1);
    q = w.map() with (item.foo);
    q = w.find() with ((w2.sum() with (item.index)) > 0);
    q = w.find() with (item.index > 0 && w2.sum() > 0);
    // verilator lint_off NONSTD
    q = w.find() with (item.index > 0 && w2.min().size() > 0);
    // verilator lint_on NONSTD
    // A method called on the rejected index, or on its result, gives no further error
    r = w.sum() with (int'(item.index.getc(0)));
    r = w.sum() with (item.index.substr(0, 1).len());
    r = w.sum() with (item.index.len() + item.index.substr(0, 1).len());
    q = w.map() with (item.index.tolower().len());
    r = w.sum() with (item.index[0]);
  end
endmodule
