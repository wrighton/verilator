// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
`define check_range(gotv,minv,maxv) do if ((gotv) < (minv) || (gotv) > (maxv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d-%0d\n", `__FILE__,`__LINE__, (gotv), (minv), (maxv)); `stop; end while(0);
// verilog_format: on

// Constraints whose conditions read only state, also by functions of an object that is not
// random, which are called at each randomize() (IEEE 1800-2023 18.5.6)

class StateFns;
  int st_a = 15;
  bit st_b = 0;
  int n_called = 0;
  function int fn_a(int ofs);
    return st_a - ofs;
  endfunction
  function bit fn_b();
    ++n_called;
    return !st_b;
  endfunction
endclass

// Nothing in the chain is random, so it only decides whether randomize() succeeds
class ElseIfCls;
  StateFns st;
  int e0 = 4;
  int e1 = 0;
  rand bit [7:0] e2;
  constraint c_e01 {
    if (st.fn_b() && st.fn_a(2) >= 20) e0 <= 10;
    else
    if (!st.fn_b()) {
      e1 > 0;
      if (e0 > 6) {e1 >= 2;}
    } else
    if (st.fn_a(0) < 5 || e0 == 1) e0 == 0;
  }
  constraint c_e2 {e2 inside {[40 : 43]};}
  function new(StateFns st);
    this.st = st;
  endfunction
endclass

// The chain chooses among constraints on random members
class SoftCls;
  StateFns st;
  rand int s0;
  rand int s1;
  constraint c_s0 {
    if (!st.fn_b()) {
      s0 == 7;
    } else
    if (st.fn_a(3) > 18) s0 inside {[1 : 2]};
    else
    if (st.fn_a(3) > 8) s0 inside {[3 : 4]};
    else {
      s0 > 4;
      s0 < 7;
    }
  }
  constraint c_s1 {s1 inside {[-3 : -1]};}
  function new(StateFns st);
    this.st = st;
  endfunction
endclass

// Soft constraints in the chain win over the earlier one outside (18.5.13)
class InlineCls;
  StateFns st;
  rand int w0;
  constraint c_base {soft w0 == 30;}
  constraint c_cond {
    if (st.fn_a(0) > 30) soft w0 == 10;
    else
    if (st.st_b) soft w0 == 5;
  }
  constraint c_lim {w0 inside {[0 : 90]};}
  function new(StateFns st);
    this.st = st;
  endfunction
endclass

module t;
  int randomize_result;
  StateFns st;
  ElseIfCls o1;
  SoftCls o2;
  InlineCls o3;
  int e2_seen[int];

  task automatic try1(int st_a, bit st_b, int e0, int e1, int exp_ok);
    st.st_a = st_a;
    st.st_b = st_b;
    o1.e0 = e0;
    o1.e1 = e1;
    randomize_result = o1.randomize();
    `checkd(randomize_result, exp_ok);
    // State is not changed
    `checkd(o1.e0, e0);
    `checkd(o1.e1, e1);
    if (exp_ok != 0) begin
      `check_range(o1.e2, 8'd40, 8'd43);
      e2_seen[int'(o1.e2)] = 1;
    end
  endtask

  task automatic try2(int st_a, bit st_b, int low, int high);
    st.st_a = st_a;
    st.st_b = st_b;
    repeat (10) begin
      randomize_result = o2.randomize();
      `checkd(randomize_result, 1);
      `check_range(o2.s0, low, high);
      `check_range(o2.s1, -3, -1);
    end
  endtask

  task automatic try3(int st_a, bit st_b, int w0);
    st.st_a = st_a;
    st.st_b = st_b;
    randomize_result = o3.randomize();
    `checkd(randomize_result, 1);
    `checkd(o3.w0, w0);
    // Hard, so none of the soft ones holds
    randomize_result = o3.randomize() with {w0 > 60;};
    `checkd(randomize_result, 1);
    `check_range(o3.w0, 61, 90);
  endtask

  initial begin
    int n_before;
    st = new;
    o1 = new(st);
    o2 = new(st);
    o3 = new(st);

    // First branch
    try1(25, 0, 10, 0, 1);
    try1(25, 0, 11, 0, 0);
    try1(22, 0, 10, 0, 1);
    // Second, and the condition in it
    try1(25, 1, 5, 0, 0);
    try1(25, 1, 5, 1, 1);
    try1(25, 1, 7, 1, 0);
    try1(25, 1, 7, 2, 1);
    // Third
    try1(4, 0, 3, 0, 0);
    try1(4, 0, 0, 0, 1);
    try1(12, 0, 1, 0, 0);
    // No branch
    try1(12, 0, 99, 0, 1);
    try1(21, 0, 99, 0, 1);
    n_before = st.n_called;
    repeat (60) try1(12, 0, 99, 0, 1);
    `checkd(st.n_called > n_before, 1);
    `checkd(e2_seen.size(), 4);

    try2(30, 0, 1, 2);
    try2(20, 0, 3, 4);
    try2(5, 0, 5, 6);
    try2(30, 1, 7, 7);
    try2(30, 0, 1, 2);

    try3(35, 0, 10);
    try3(35, 1, 10);
    try3(20, 1, 5);
    try3(20, 0, 30);

    // The same with a chain in the call, which reads members of the object by their name
    for (int i = 0; i < 12; ++i) begin
      st.st_a = 20;
      st.st_b = i % 2 == 1;
      randomize_result = o2.randomize() with {
        if (st.fn_b() && st.st_a > 15) s0 != 3;
        else if (st.st_b) s1 == -2;
        else s1 == 0;
      };
      `checkd(randomize_result, 1);
      if (st.st_b) begin
        `checkd(o2.s0, 7);
        `checkd(o2.s1, -2);
      end
      else begin
        `checkd(o2.s0, 4);
        `check_range(o2.s1, -3, -1);
      end
    end
    st.st_a = 10;
    st.st_b = 0;
    // Its last branch is against the class's own constraint
    randomize_result = o2.randomize() with {
      if (st.fn_b() && st.st_a > 15) s0 != 3;
      else if (st.st_b) s1 == -2;
      else s1 == 0;
    };
    `checkd(randomize_result, 0);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
