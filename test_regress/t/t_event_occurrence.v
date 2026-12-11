// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each occurrence of an event wakes every process waiting on it when it occurs (IEEE 1800-2023
// 15.5.1, 15.5.2), and an 'iff' qualifies the occurrence when it occurs (9.4.2.3)

interface bus_if;
  logic [3:0] d = 0;
  event ev;
endinterface

class Waiter;
  int seen = 0;
  task automatic fire(ref event e);
    ->e;
  endtask
  task automatic wait_iff(ref event e, ref bit en);
    @(e iff en);
    seen = int'($time);
  endtask
endclass

module t;
  // Test: a waiter on an element wakes when the occurrence is followed by a wait on the same
  // element in the same time step
  event q[8];
  int q_plain = 0;
  int q_late = 0;
  initial begin
    #1;
    @(q[7]);
    q_plain = int'($time);
  end
  initial begin
    #4;
    ->q[7];
    @(q[7]);
    q_late = int'($time);
  end
  initial begin
    #6;
    ->q[7];
  end

  // Test: a waiter on an element selected by a variable wakes when the occurrence is followed by
  // a wait on the same element through another expression
  event a[2];
  int a_idx;
  bit a_en;
  int a_seen = 0;
  initial begin
    a_idx = 1;
    a_en = 1'b0;
    #1;
    @(a[a_idx]);
    a_seen = int'($time);
  end
  initial begin
    #4;
    ->a[1];
    @(a[1] iff a_en);
  end

  // Test: selecting an element fired earlier is not an occurrence
  event s[int];
  int s_key = 7;
  int s_wakes = 0;
  int s_time = 0;
  always @(s[s_key]) begin
    s_wakes += 1;
    s_time = int'($time);
  end
  initial begin
    #1;
    ->s[9];
    #1;
    s_key = 9;
    #2;
    ->s[9];
  end

  // Test: the condition true when the event occurs qualifies the occurrence, though false before
  // the waiters are evaluated
  event l;
  bit l_en = 1'b0;
  int l_seen = 0;
  int l_wakes = 0;
  initial begin
    #1;
    @(l iff l_en);
    l_seen = int'($time);
  end
  always @(l iff l_en) l_wakes += 1;
  initial begin
    #5;
    l_en = 1'b1;
    ->l;
    l_en = 1'b0;
  end

  // Test: the condition false when the event occurs does not qualify the occurrence, though true
  // when a later wait with the same condition starts
  event f;
  bit f_en = 1'b0;
  int f_seen = 0;
  initial begin
    #1;
    @(f iff f_en);
    f_seen = int'($time);
  end
  initial begin
    #6;
    ->f;
    f_en = 1'b1;
    @(f iff f_en);
  end
  initial begin
    #8;
    ->f;
  end

  // Test: the condition false when the event occurs through another expression does not qualify
  // the occurrence, though true when another wait on the event starts
  event r[2];
  int r_idx;
  bit r_en = 1'b0;
  int r_seen = 0;
  initial begin
    r_idx = 1;
    #1;
    @(r[1] iff r_en);
    r_seen = int'($time);
  end
  initial begin
    #3;
    ->r[r_idx];
    r_en = 1'b1;
    @(r[1]);
  end
  initial begin
    #5;
    ->r[1];
  end

  // Test: likewise for an event triggered by an always block
  logic k_clk = 1'b0;
  event k;
  bit k_en = 1'b0;
  int k_seen = 0;
  always @(posedge k_clk) begin
    ->k;
    k_en = 1'b1;
  end
  initial begin
    @(k iff k_en);
    k_seen = int'($time);
  end
  initial begin
    #2;
    k_clk = 1'b1;
    #1;
    k_clk = 1'b0;
    #1;
    k_clk = 1'b1;
  end

  // Test: likewise for the condition written false again by the always block triggering the event
  logic p_clk = 1'b0;
  event p;
  bit p_en = 1'b0;
  int p_seen = 0;
  always @(p iff p_en) p_seen = int'($time);
  always @(posedge p_clk) begin
    p_en = 1'b1;
    ->p;
    p_en = 1'b0;
  end
  initial begin
    #2;
    p_clk = 1'b1;
  end

  // Test: the condition true when the event occurs through another expression qualifies the
  // occurrence, though false at an earlier occurrence in the time step
  event m[3];
  int m_idx = 1;
  bit m_en = 1'b0;
  int m_seen = 0;
  always @(m[1] iff m_en) m_seen = int'($time);
  initial begin
    #4;
    ->m[1];
    m_en = 1'b1;
    ->m[m_idx];
  end

  // Test: likewise for an interface event triggered through a virtual interface
  bit mv_en = 1'b0;
  int mv_seen = 0;
  bus_if mv_bus ();
  virtual bus_if mv_vbus;
  always @(mv_bus.ev iff mv_en) mv_seen = int'($time);
  initial begin
    mv_vbus = mv_bus;
    #4;
    ->mv_bus.ev;
    mv_en = 1'b1;
    ->mv_vbus.ev;
  end

  // Test: likewise for an event triggered through a reference
  event w;
  bit w_en = 1'b0;
  int w_seen = 0;
  Waiter w_firer = new;
  always @(w iff w_en) w_seen = int'($time);
  initial begin
    #4;
    ->w;
    w_en = 1'b1;
    w_firer.fire(w);
  end

  // Test: a write after an occurrence to what the condition reads, before an occurrence of
  // another event, is seen by the second occurrence only
  event two_a;
  event two_b;
  bit two_gate = 1'b0;
  bit two_nested = 1'b1;
  bit two_clk = 1'b0;
  int two_a_seen = 0;
  int two_b_seen = 0;
  always @(two_a iff two_gate) two_a_seen = int'($time);
  always @(two_b iff two_gate) two_b_seen = int'($time);
  always @(posedge two_clk) begin
    two_gate = 1'b1;
    if (two_nested) begin
      ->two_a;
    end
    two_gate = 1'b0;
    ->two_b;
  end
  initial #2 two_clk = 1'b1;

  // Test: a wait starting after an occurrence with the condition true is not woken by it
  event n;
  bit n_en = 1'b1;
  int n_seen = 0;
  initial begin
    #2;
    ->n;
    @(n iff n_en);
    n_seen = int'($time);
  end
  initial begin
    #4;
    ->n;
  end

  // Test: an occurrence of another element than the one waited on does not wake the waiter
  event x[2];
  bit x_idx = 1'b0;
  bit x_en = 1'b1;
  int x_seen = 0;
  initial begin
    #1;
    @(x[x_idx] iff x_en);
    x_seen = int'($time);
  end
  initial begin
    #2;
    x_idx = 1'b1;
    ->x[x_idx];
    x_idx = 1'b0;
    #1;
    ->x[x_idx];
  end

  // Test: triggering an element out of range is not an occurrence of an element waited on
  event y[2];
  int y_idx = 3;
  bit y_en = 1'b1;
  int y_wakes = 0;
  int y_seen = 0;
  always @(y[y_idx] iff y_en) begin
    y_wakes += 1;
    y_seen = int'($time);
  end
  initial begin
    #2;
    ->y[y_idx];
    y_idx = 0;
    #1;
    ->y[y_idx];
  end

  // Test: a process waiting on an event wakes once for each occurrence, also when a wait on the
  // event starts after the waiters woke, while other waits keep the time step evaluating
  logic o_clk = 1'b0;
  event o;
  int o_wakes = 0;
  bus_if o_bus ();
  virtual bus_if o_vbus;
  always @(o) o_wakes += 1;
  initial begin
    forever begin
      @(posedge o_clk or o);
    end
  end
  initial begin
    o_vbus = o_bus;
    #0;
    forever begin
      @(o_vbus.d);
    end
  end
  initial begin
    for (int i = 1; i <= 8; ++i) begin
      #1;
      o_clk = ~o_clk;
      if (i % 2 == 0) begin
        ->o;
      end
    end
  end

  // Test: a wait on an interface event wakes when the event is triggered through a virtual
  // interface
  bit v_en = 1'b1;
  int v_seen = 0;
  bus_if v_bus ();
  virtual bus_if v_vbus;
  initial begin
    v_vbus = v_bus;
    @(v_bus.ev iff v_en);
    v_seen = int'($time);
  end
  initial begin
    #3;
    ->v_vbus.ev;
  end

  // Test: a wait with a condition starting through a virtual interface does not take an
  // occurrence from the processes waiting on the interface event otherwise
  bit pi_en = 1'b1;
  int pi_seen = 0;
  bus_if pi_bus ();
  virtual bus_if pi_vbus;
  always @(pi_bus.ev) pi_seen = int'($time);
  initial begin
    pi_vbus = pi_bus;
    #2;
    ->pi_bus.ev;
    @(pi_vbus.ev iff pi_en);
  end

  // Test: likewise for a wait starting on an event selected by a conditional operator
  event pc_a;
  event pc_b;
  bit pc_sel = 1'b0;
  bit pc_en = 1'b1;
  int pc_seen = 0;
  always @(pc_a) pc_seen = int'($time);
  initial begin
    #1;
    pc_sel = 1'b1;
    #1;
    ->pc_a;
    @((pc_sel ? pc_a : pc_b) iff pc_en);
  end

  // Test: likewise for a wait with a condition starting on the event the processes wait on
  event pg_e;
  bit pg_en = 1'b1;
  int pg_wakes = 0;
  always @(pg_e) pg_wakes += 1;
  initial begin
    #2;
    ->pg_e;
    @(pg_e iff pg_en);
  end
  initial begin
    #5;
    ->pg_e;
  end

  // Test: a wait starting on an event stored in a container does not take an occurrence from the
  // processes already waiting on the event
  class EventBox;
    event q[$];
    event d[];
    event a[int];
    event w[*];
    function void put(event x);
      q.push_back(x);
      d = new[1];
      d[0] = x;
      a[0] = x;
      w[0] = x;
    endfunction
  endclass
  event b;
  int b_early = 0;
  int b_late = 0;
  EventBox b_box = new;
  initial b_box.put(b);
  always @(b) b_early += 1;
  initial begin
    #2;
    ->b;
    @(b_box.q[0]);
    b_late += 1;
  end
  initial begin
    #3;
    ->b;
    @(b_box.d[0]);
    b_late += 1;
  end
  initial begin
    #4;
    ->b;
    @(b_box.a[0]);
    b_late += 1;
  end
  initial begin
    #5;
    ->b;
    @(b_box.w[0]);
    b_late += 1;
  end

  // Test: static waiters wake when a class method waits on the event after the occurrence, and a
  // class method waiting wakes when a static wait starts after the occurrence
  event d;
  bit d_en = 1'b1;
  int d_plain = 0;
  Waiter d_late = new;
  Waiter d_early = new;
  initial begin
    #1;
    @d;
    d_plain = int'($time);
  end
  initial begin
    #1;
    d_early.wait_iff(d, d_en);
  end
  initial begin
    #7;
    ->d;
    fork
      d_late.wait_iff(d, d_en);
    join_none
    @d;
  end

  initial begin
    #9;
    `checkd(o_wakes, 4);
    `checkd(v_seen, 3);
    `checkd(b_early, 4);
    `checkd(b_late, 3);
    `checkd(f.triggered, 1'b0);
    `checkd(q_plain, 4);
    `checkd(q_late, 6);
    `checkd(a_seen, 4);
    `checkd(s_wakes, 1);
    `checkd(s_time, 4);
    `checkd(l_seen, 5);
    `checkd(l_wakes, 1);
    `checkd(f_seen, 8);
    `checkd(k_seen, 4);
    `checkd(r_seen, 5);
    `checkd(p_seen, 2);
    `checkd(m_seen, 4);
    `checkd(mv_seen, 4);
    `checkd(w_seen, 4);
    `checkd(n_seen, 4);
    `checkd(two_a_seen, 2);
    `checkd(two_b_seen, 0);
    `checkd(pi_seen, 2);
    `checkd(pc_seen, 2);
    `checkd(pg_wakes, 2);
    `checkd(x_seen, 3);
    `checkd(y_wakes, 1);
    `checkd(y_seen, 3);
    `checkd(d_plain, 7);
    `checkd(d_early.seen, 7);
    `checkd(d_late.seen, 0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
