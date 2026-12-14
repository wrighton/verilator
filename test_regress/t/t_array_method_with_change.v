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
  int q[$];
  int dd[];
  int f[4];
  int r[$];

  function automatic int pushb(int v);
    q.push_back(0);
    return v;
  endfunction
  function automatic int pushf(int v);
    q.push_front(0);
    return v;
  endfunction
  function automatic int grow(int v);
    dd = new[dd.size() + 1] (dd);
    return v;
  endfunction
  function automatic int shrink(int v);
    if (dd.size() > 1) dd = new[dd.size() - 1] (dd);
    return v;
  endfunction

  initial begin
    // Test: a 'with' clause of min and max that grows the queue. The results are unpredictable
    // (IEEE 1800-2023 7.12), so only completing is checked
    q = '{5, 9, 3};
    r = q.max with (pushb(item));
    q = '{5, 9, 3};
    r = q.min with (pushb(item));
    // Test: a queue of many elements
    q = {};
    for (int i = 0; i < 5000; ++i) q.push_back(i);
    r = q.max with (pushb(item));
    q = {};
    for (int i = 0; i < 5000; ++i) q.push_back(i);
    r = q.min with (pushb(-item));
    q = {};
    for (int i = 0; i < 5000; ++i) q.push_back(i);
    r = q.max with (pushb(item.index));
    q = {};
    for (int i = 0; i < 5000; ++i) q.push_front(i);
    r = q.min with (pushf(item.index) + 0);
    dd = '{5, 9, 3};
    r = dd.max with (grow(item));
    dd = '{5, 9, 3};
    r = dd.min with (grow(item));
    // Test: a 'with' clause that shrinks the array. The result is unpredictable (IEEE 1800-2023
    // 7.12), so only that it is at most one element, and that the array shrank, is checked
    q = {};
    for (int i = 0; i < 1000; ++i) q.push_back(i);
    r = q.max with (q.pop_back() + item);
    `checkh(r.size() <= 1, 1'b1);
    `checkh(q.size() < 1000, 1'b1);
    q = {};
    for (int i = 0; i < 1000; ++i) q.push_back(i);
    r = q.min with (q.pop_front() + item);
    `checkh(r.size() <= 1, 1'b1);
    `checkh(q.size() < 1000, 1'b1);
    dd = new[1000];
    for (int i = 0; i < 1000; ++i) dd[i] = i;
    r = dd.max with (shrink(item));
    `checkh(r.size() <= 1, 1'b1);
    `checkh(dd.size() < 1000, 1'b1);
    // The element of the largest value stays, but the index found moves past the end, so it
    // is not returned. IEEE 1800-2023 7.12 leaves this unpredictable; the check pins the
    // result this simulator gives
    q = '{101, 102, 103};
    r = q.max with (q.pop_front() + item);
    `checkh(r.size(), 0);
    `checkh(q.size() < 3, 1'b1);
    // Test: one of the elements of the smallest or largest 'with' value is taken (7.12.1)
    q = '{30, 10, 11, 20, 31};
    r = q.min with (item / 10);
    `checkh(r.size(), 1);
    `checkh(r[0] inside {10, 11}, 1'b1);
    r = q.max with (item / 10);
    `checkh(r.size(), 1);
    `checkh(r[0] inside {30, 31}, 1'b1);
    f = '{21, 10, 20, 11};
    r = f.min with (item / 10);
    `checkh(r[0] inside {10, 11}, 1'b1);
    r = f.max with (item / 10);
    `checkh(r[0] inside {21, 20}, 1'b1);
    q = '{30, 10, 11, 20};
    r = q.min with (item.index / 2);
    `checkh(r[0] inside {30, 10}, 1'b1);
    r = q.max with (item.index / 2);
    `checkh(r[0] inside {11, 20}, 1'b1);
    r = f.min with (item.index / 2);
    `checkh(r[0] inside {21, 10}, 1'b1);
    r = f.max with (item.index / 2);
    `checkh(r[0] inside {20, 11}, 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
