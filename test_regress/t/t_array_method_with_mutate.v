// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

typedef class Node;

// A container of elements that hold it, so a 'with' clause can change it through 'item'
class Holder;
  Node q[$];
endclass

class Node;
  Holder h;
  int v;
endclass

// Array methods whose 'with' clause changes the array: the result is unpredictable (IEEE 1800-2023
// 7.12), but each element is read only while the array has it
module t;
  localparam int N = 200;  // Elements, over several blocks of the queue's storage

  int q[$];
  string sq[$];
  int d[];
  int aa[int];
  int mode;  // How the clause changes the array

  // Remove the last element, add one, remove the last two, or neither
  function automatic int qchange();
    if (mode == 1) void'(q.pop_back());
    else if (mode == 2) q.push_back(7);
    else if (mode == 3 && q.size() > 1) q = q[0:$-2];
    return 0;
  endfunction
  // Remove the first element, the one visited first
  // Remove all the elements at the last one
  function automatic int qclearlast(int x);
    if (x == N - 1) q.delete();
    return x;
  endfunction
  function automatic int sqchange();
    void'(sq.pop_front());
    return 0;
  endfunction
  function automatic int dchange();
    if (mode == 1) d = new[d.size() - 1] (d);
    else if (mode == 2) d = new[d.size() + 1] (d);
    return 0;
  endfunction
  // Remove the element's key, remove the next key, or add a key
  function automatic int achange(int key);
    if (mode == 1) aa.delete(key);
    else if (mode == 2) aa.delete(key + 1);
    else if (mode == 3) aa[key + N] = 1;
    return 0;
  endfunction

  task automatic qfill();
    q.delete();
    for (int i = 0; i < N; ++i) q.push_back(i);
  endtask
  task automatic dfill();
    d = new[N];
    foreach (d[i]) d[i] = i;
  endtask
  task automatic afill();
    aa.delete();
    for (int i = 0; i < N; ++i) aa[i] = i;
  endtask

  initial begin
    int r[$];
    int ri[$];
    int ra[int];
    int s;
    // Queue: shrinking by one each element visits half of them, growing visits those it had
    for (int m = 1; m <= 2; ++m) begin
      automatic int visits = m == 1 ? N / 2 : N;
      mode = m;
      qfill();
      r = q.find with (qchange() + item >= 0);
      `checkd(r.size(), visits);
      qfill();
      ri = q.find_index with (qchange() + item >= 0);
      `checkd(ri.size(), visits);
      qfill();
      r = q.find_first with (qchange() + item < 0);
      `checkd(r.size(), 0);
      qfill();
      ri = q.find_first_index with (qchange() + item < 0);
      `checkd(ri.size(), 0);
      qfill();
      r = q.find_last with (qchange() + item < 0);
      `checkd(r.size(), 0);
      qfill();
      ri = q.find_last_index with (qchange() + item < 0);
      `checkd(ri.size(), 0);
      qfill();
      r = q.unique with (qchange() + item);
      `checkd(r.size(), visits);
      qfill();
      ri = q.unique_index with (qchange() + item);
      `checkd(ri.size(), visits);
      qfill();
      r = q.map with (qchange() + item);
      `checkd(r.size(), visits);
      qfill();
      s = q.sum with (qchange() + 1);
      `checkd(s, visits);
      qfill();
      s = q.product with (qchange() + 1);
      `checkd(s, 1);
      qfill();
      s = q.and with (qchange() + 1);
      `checkd(s, 1);
      qfill();
      s = q.or with (qchange() + 1);
      `checkd(s, 1);
      qfill();
      s = q.xor with (qchange() + 1);
      `checkd(s, visits % 2);
      qfill();
      r = q.min with (qchange() + item);
      `checkd(r[0], 0);
      qfill();
      r = q.max with (qchange() + item);
      `checkd(r[0], visits == N ? N - 1 : visits - 1);
      qfill();
      q.sort with (qchange() - item);
      `checkd(q[0], visits - 1);
      qfill();
      q.rsort with (qchange() + item);
      `checkd(q[0], visits - 1);
    end
    // Faster than visited from the end
    mode = 3;
    qfill();
    r = q.find_last with (qchange() + item < 0);
    `checkd(r.size(), 0);
    qfill();
    ri = q.find_last_index with (qchange() + item < 0);
    `checkd(ri.size(), 0);
    // Sorted are the elements given a key that the array still has
    qfill();
    q.sort with (qchange() - item);
    `checkd(q.size(), (N - 1) / 3);
    `checkd(q[0], (N - 1) / 3 - 1);
    // Removing the element visited, of a type that owns storage
    begin
      string rs[$];
      for (int i = 0; i < N; ++i) sq.push_back($sformatf("element %0d, longer than inline", i));
      rs = sq.find with (sqchange() + item.len() > 0);
      `checkd(rs.size(), N / 2);
      if (rs[0] != "element 0, longer than inline") `stop;
    end
    // Dynamic array, reallocated smaller or larger
    for (int m = 1; m <= 2; ++m) begin
      automatic int visits = m == 1 ? N / 2 : N;
      mode = m;
      dfill();
      r = d.find with (dchange() + item >= 0);
      `checkd(r.size(), visits);
      dfill();
      ri = d.find_last_index with (dchange() + item < 0);
      `checkd(ri.size(), 0);
      dfill();
      r = d.unique with (dchange() + item);
      `checkd(r.size(), visits);
      dfill();
      s = d.sum with (dchange() + 1);
      `checkd(s, visits);
      dfill();
      r = d.max with (dchange() + item);
      `checkd(r[0], visits == N ? N - 1 : visits - 1);
      dfill();
      d.sort with (dchange() - item);
      `checkd(d[0], visits - 1);
    end
    // Associative array: each key it had first is visited unless the clause removed it
    for (int m = 1; m <= 3; ++m) begin
      automatic int visits = m == 2 ? N / 2 : N;
      mode = m;
      afill();
      r = aa.find with (achange(item.index) + item >= 0);
      `checkd(r.size(), visits);
      afill();
      ri = aa.find_index with (achange(item.index) + item >= 0);
      `checkd(ri.size(), visits);
      afill();
      r = aa.find_first with (achange(item.index) + item < 0);
      `checkd(r.size(), 0);
      afill();
      ri = aa.find_first_index with (achange(item.index) + item < 0);
      `checkd(ri.size(), 0);
      afill();
      r = aa.find_last with (achange(item.index) + item < 0);
      `checkd(r.size(), 0);
      afill();
      ri = aa.find_last_index with (achange(item.index) + item < 0);
      `checkd(ri.size(), 0);
      afill();
      r = aa.unique with (achange(item.index) + item);
      `checkd(r.size(), visits);
      afill();
      ri = aa.unique_index with (achange(item.index) + item);
      `checkd(ri.size(), visits);
      afill();
      ra = aa.map with (achange(item.index) + item);
      `checkd(ra.size(), visits);
      `checkd(ra.exists(0), 1);
      afill();
      r = {aa.map with (achange(item.index) + item)};  // Its values
      `checkd(r.size(), visits);
      `checkd(r[0], 0);
      afill();
      s = aa.sum with (achange(item.index) + 1);
      `checkd(s, visits);
      afill();
      s = aa.product with (achange(item.index) + 1);
      `checkd(s, 1);
      afill();
      s = aa.and with (achange(item.index) + 1);
      `checkd(s, 1);
      afill();
      s = aa.or with (achange(item.index) + 1);
      `checkd(s, 1);
      afill();
      s = aa.xor with (achange(item.index) + 1);
      `checkd(s, visits % 2);
      // The element found was removed, or the largest visited key remains
      afill();
      r = aa.min with (achange(item.index) + item);
      `checkd(r.size(), m == 1 ? 0 : 1);
      afill();
      r = aa.max with (achange(item.index) + item);
      `checkd(r.size(), m == 1 ? 0 : 1);
      if (m != 1) `checkd(r[0], m == 2 ? N - 2 : N - 1);
    end
    // Changed through the 'with' item, by a method of a member
    begin
      Holder hh;
      Node n;
      Node rn[$];
      hh = new;
      for (int i = 0; i < N; ++i) begin
        n = new;
        n.h = hh;
        n.v = i;
        hh.q.push_back(n);
      end
      rn = hh.q.find with (item.h.q.pop_front().v * 0 + item.v >= 0);
      `checkd(rn.size(), N / 2);
      while (hh.q.size() < N) hh.q.push_back(n);
      s = hh.q.sum with (item.h.q.pop_back().v * 0 + 1);
      `checkd(s, N / 2);
      while (hh.q.size() < N) hh.q.push_back(n);
      ri = hh.q.find_last_index with (item.h.q.pop_front().v * 0 + item.v < 0);
      `checkd(ri.size(), 0);
    end
`ifdef VERILATOR
    // Changed by $c
    qfill();
    r = q.find with (int'($c(q, ".pop_front()")) * 0 + item >= 0);
    `checkd(r.size(), N / 2);
    afill();
    r = aa.find with (int'($c("(", aa, ".erase(", item.index + 1, "), 0)")) * 0 + item >= 0);
    `checkd(r.size(), N / 2);
`endif

    // A clause that calls a function but leaves the array as it is: the results are as for a
    // clause without the call
    mode = 0;
    q = '{3, 5, 3, 7, 5};
    r = q.find_first with (qchange() + item == 5);
    `checkd(r.size(), 1);
    `checkd(r[0], 5);
    ri = q.find_first_index with (qchange() + item == 5);
    `checkd(ri.size(), 1);
    `checkd(ri[0], 1);
    r = q.find_last with (qchange() + item == 5);
    `checkd(r.size(), 1);
    `checkd(r[0], 5);
    ri = q.find_last_index with (qchange() + item == 5);
    `checkd(ri.size(), 1);
    `checkd(ri[0], 4);
    r = q.unique with (qchange() + item);
    `checkd(r.size(), 3);
    ri = q.unique_index with (qchange() + item);
    `checkd(ri.size(), 3);
    `checkd(ri[2], 3);
    aa.delete();
    aa[1] = 5;
    aa[2] = 3;
    aa[4] = 5;
    aa[6] = 7;
    r = aa.find_first with (achange(item.index) + item == 5);
    `checkd(r.size(), 1);
    ri = aa.find_first_index with (achange(item.index) + item == 5);
    `checkd(ri.size(), 1);
    `checkd(ri[0], 1);
    r = aa.find_last with (achange(item.index) + item == 5);
    `checkd(r.size(), 1);
    ri = aa.find_last_index with (achange(item.index) + item == 5);
    `checkd(ri.size(), 1);
    `checkd(ri[0], 4);
    r = aa.unique with (achange(item.index) + item);
    `checkd(r.size(), 3);
    // The element found removed by the clause
    qfill();
    r = q.max with (qclearlast(item));
    `checkd(r.size(), 0);
    qfill();
    r = q.min with (N - qclearlast(item));
    `checkd(r.size(), 0);
    // Changed by an inner clause
    begin
      int one[$];
      one = '{0};
      mode = 1;
      qfill();
      r = q.find with ((one.sum with (qchange())) + item >= 0);
      `checkd(r.size(), N / 2);
    end
    // Changed by a method of the array itself
    qfill();
    r = q.find with (q.pop_back() * 0 + item >= 0);
    `checkd(r.size(), N / 2);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
