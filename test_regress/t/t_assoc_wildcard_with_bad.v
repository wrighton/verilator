// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// An error within the 'with' clause or the receiver of a method of a wildcard associative array
// is the only error of the call (IEEE 1800-2023 7.8.1)
module t;
  typedef struct {int f;} st_t;
  typedef int wt[*];
  initial begin
    int w[*];
    wt tw;
    event e;
    int wi[int][*];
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
    r = w.sum() with (item.index[10]);
    r = w.map() with (item.index)[0].len();
    // A rejected index within the arguments of such a method is reported too
    r = w.sum() with (item.index.substr(0, item.index.len()).len());
    // Also on a wildcard array of a typedef
    q = tw.find() with (item.index == "a");
    // The result of such a call keeps its type, which an assignment checks, unlike a value
    // standing for an erroring one, whose type is unknown
    q = w.sum() with (item.index == "a");
    q = w.map() with (item.index)[0].len();
    // An error of the receiver gives no non-standard warning of the call
    q = wi[st].min();
    // A find method requires a Boolean 'with' expression (IEEE 1800-2023 7.12.1)
    q = w.find() with (s);
    q = w.find() with (st);
    // A warning within the clause leaves the non-standard warning of the call
    q = w.find() with (item == 33'h1);
    // An event is a Boolean value, true unless null (IEEE 1800-2023 15.5.5.3)
    q = w.find() with (e);
  end
endmodule
