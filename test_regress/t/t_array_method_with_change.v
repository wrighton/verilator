// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define STRINGIFY(x) `"x`"
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A pure method, whose override is not
class Keyer;
  int calls;
  int mq[$];
  virtual function int key(int v);
    return v;
  endfunction
endclass

class GrowKeyer extends Keyer;
  virtual function int key(int v);
    ++calls;
    mq.push_back(0);
    return v;
  endfunction
endclass

typedef class Node;

class Holder;
  Node q[$];
endclass

class Node;
  Holder h;
  int v;
endclass

module t;
  int q[$];
  int dd[];
  int f[4];
  int z[1:2];
  int r[$];
  int r2[$];
  int calls;
  int seed2;
  int key;
  Keyer kb;
  GrowKeyer gk;
  int fd;
  int fd2;
  int c;
  string s;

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
  // A call of a virtual method that grows the queue through its object
  function automatic int wrap(int v);
    return kb.key(v);
  endfunction
  // A function that grows a queue through a class member, and counts its calls
  function automatic int grow_member(int v);
    ++calls;
    gk.mq.push_back(0);
    return v;
  endfunction
  function automatic int count(int v);
    ++calls;
    return v;
  endfunction

  initial begin
    // Test: a 'with' clause of min and max that grows the queue. The results are unpredictable
    // (IEEE 1800-2023 7.12), so only completing is checked
    q = '{5, 9, 3};
    r = q.max with (pushb(item));
    q = '{5, 9, 3};
    r = q.min with (pushb(item));
    // Test: a queue of many elements; the result is an extreme of the final queue
    q = {};
    for (int i = 0; i < 5000; ++i) q.push_back(i);
    r = q.max with (pushb(item));
    r2 = q.max;
    `checkh(r.size(), 1);
    `checkh(r[0], r2[0]);
    q = {};
    for (int i = 0; i < 5000; ++i) q.push_back(i);
    r = q.min with (pushb(-item));
    r2 = q.min with (-item);
    `checkh(r.size(), 1);
    `checkh(r[0], r2[0]);
    // Test: the clause grows the queue in an inner clause
    q = {};
    for (int i = 0; i < 5000; ++i) q.push_back(i);
    r = q.max with (z.sum(y) with (pushb(item)));
    r2 = q.max;
    `checkh(r.size(), 1);
    `checkh(r[0], r2[0]);
    // Test: the clause grows the queue in an inner min of a fixed-size array
    q = {};
    for (int i = 0; i < 5000; ++i) q.push_back(i);
    f = '{4, 3, 2, 1};
    r = q.max with (f.min(y) with (pushb(y)) [0] + item);
    r2 = q.max;
    `checkh(r[0], r2[0]);
    // Test: a virtual method, called directly or by a function, grows the queue; each element
    // is evaluated once
    gk = new;
    kb = gk;
    for (int i = 0; i < 1000; ++i) gk.mq.push_back(i);
    r = gk.mq.max with (kb.key(item));
    r2 = gk.mq.max;
    `checkh(r.size(), 1);
    `checkh(r[0], r2[0]);
    `checkh(gk.calls, 1000);
    gk.mq = {};
    gk.calls = 0;
    for (int i = 0; i < 1000; ++i) gk.mq.push_back(i);
    r = gk.mq.max with (wrap(item));
    r2 = gk.mq.max;
    `checkh(r[0], r2[0]);
    `checkh(gk.calls, 1000);
    // Test: a function grows the queue through a class member
    gk.mq = {};
    calls = 0;
    for (int i = 0; i < 1000; ++i) gk.mq.push_back(i);
    r = gk.mq.max with (grow_member(item));
    r2 = gk.mq.max;
    `checkh(r[0], r2[0]);
    `checkh(calls, 1000);
    // Test: a function without a side effect on the queue is evaluated once for each element
    q = '{30, 10, 20};
    calls = 0;
    r = q.min with (count(item));
    `checkh(r[0], 10);
    `checkh(calls, 3);
    // Test: random keys are drawn once for each element, in element order
    q = '{1, 2, 3, 4, 5, 6, 7, 8};
    void'($urandom(7));
    r = q.min with ($random);
    key = $urandom;
    void'($urandom(7));
    for (int i = 0; i < 8; ++i) seed2 = $random;
    `checkh(key, $urandom);
    void'($urandom(7));
    r = q.max with (int'($urandom));
    key = $urandom;
    void'($urandom(7));
    for (int i = 0; i < 8; ++i) seed2 = $urandom;
    `checkh(key, $urandom);
    void'($urandom(7));
    r = q.max with ($urandom_range(0, 9) * 0 + item);
    `checkh(r[0], 8);
    key = $urandom;
    void'($urandom(7));
    for (int i = 0; i < 8; ++i) seed2 = $urandom_range(0, 9);
    `checkh(key, $urandom);
    // Test: a file is read once for each element, and opened once for each element
    fd = $fopen({`STRINGIFY(`TEST_OBJ_DIR), "/chars.txt"}, "w");
    $fwrite(fd, "abcdefghij\n1\n22\n333\n");
    $fclose(fd);
    fd = $fopen({`STRINGIFY(`TEST_OBJ_DIR), "/chars.txt"}, "r");
    r = q.min with ($fgetc(fd) * 0 + item);
    `checkh(r[0], 1);
    `checkh($ftell(fd), 8);
    c = $fgetc(fd);
    c = $fgetc(fd);
    c = $fgetc(fd);
    q = '{1, 2, 3};
    r = q.min with ($fgets(s, fd) * 0 + item);
    `checkh(r[0], 1);
    `checkh(s == "333\n", 1'b1);
    `checkh($ftell(fd), 20);
    $fclose(fd);
    fd = $fopen({`STRINGIFY(`TEST_OBJ_DIR), "/chars.txt"}, "r");
    c = $fgetc(fd);
    r = q.min with ($ungetc(88, fd) * 0 + item);
    `checkh(r[0], 1);
    for (int i = 0; i < 3; ++i) `checkh($fgetc(fd), 88);
    `checkh($fgetc(fd), 98);
    $fclose(fd);
    q = '{1, 2, 3, 4, 5, 6, 7, 8};
    fd = $fopen("/dev/null", "r");
    r = q.min with ($fopen("/dev/null", "r") * 0 + item);
    fd2 = $fopen("/dev/null", "r");
    `checkh(r[0], 1);
    `checkh(fd - fd2, 9);
    q = {};
    for (int i = 0; i < 5000; ++i) q.push_back(i);
    r = q.max with (pushb(item.index));
    q = {};
    for (int i = 0; i < 5000; ++i) q.push_front(i);
    r = q.min with (pushf(item.index) + 0);
    dd = new[5000];
    for (int i = 0; i < 5000; ++i) dd[i] = i;
    r = dd.max with (grow(item));
    r2 = dd.max;
    `checkh(r.size(), 1);
    `checkh(r[0], r2[0]);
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
    // Test: a 'with' clause that shrinks an array that is a class member
    gk.mq = {};
    for (int i = 0; i < 1000; ++i) gk.mq.push_back(i);
    r = gk.mq.max with (gk.mq.pop_back() + item);
    `checkh(r.size() <= 1, 1'b1);
    `checkh(gk.mq.size() < 1000, 1'b1);
    // Test: a 'with' clause that shrinks the array through the 'with' item
    begin
      Holder hh;
      Node n;
      Node rn[$];
      Node nq[$];
      hh = new;
      for (int i = 0; i < 2000; ++i) begin
        n = new;
        n.h = hh;
        n.v = i % 97;
        hh.q.push_back(n);
      end
      rn = hh.q.min with (item.h.q.pop_front().v * 0 + item.v);
      `checkh(rn.size() <= 1, 1'b1);
      `checkh(hh.q.size() < 2000, 1'b1);
      // In an inner clause, through the outer clause's item
      for (int i = 0; i < 2000; ++i) hh.q.push_back(hh.q[0]);
      rn = hh.q.max(x) with (z.sum(y) with (x.h.q.pop_front().v * 0 + y) + x.v);
      `checkh(rn.size() <= 1, 1'b1);
      // By an assignment through the item
      for (int i = 0; i < 2000; ++i) hh.q.push_back(n);
      nq = '{n};
      // verilator lint_off ASSIGNEQEXPR
      rn = hh.q.min with ($size((item.h.q = nq)) * 0 + item.v);
      `checkh(rn.size() <= 1, 1'b1);
      `checkh(hh.q.size(), 1);
      // To a member of every element
      hh.q = '{};
      for (int i = 0; i < 5; ++i) begin
        n = new;
        n.v = i;
        hh.q.push_back(n);
      end
      rn = hh.q.max with ((item.v = 7) + 0);
      // verilator lint_on ASSIGNEQEXPR
      foreach (hh.q[i]) `checkh(hh.q[i].v, 7);
    end
`ifdef VERILATOR
    // Test: $c, which may change the array
    q = {};
    for (int i = 0; i < 1000; ++i) q.push_back(i);
    r = q.max with ($c(q, ".pop_front()") * 0 + item);
    `checkh(r.size() <= 1, 1'b1);
    `checkh(q.size() < 1000, 1'b1);
`endif
    // Test: the first element of the smallest or largest 'with' value is taken
    q = '{30, 10, 11, 20, 31};
    r = q.min with (item / 10);
    `checkh(r[0], 10);
    r = q.max with (item / 10);
    `checkh(r[0], 30);
    dd = '{21, 10, 20, 11};
    r = dd.min with (item / 10);
    `checkh(r[0], 10);
    r = dd.max with (item / 10);
    `checkh(r[0], 21);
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
