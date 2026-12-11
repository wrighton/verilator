// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Each wait on an event started before a trigger wakes, none started after it, also when the
// event a wait reaches or selects changes, or its 'iff' is false at the trigger
// (IEEE 1800-2023 9.4.2, 15.5.2)

class Ev;
  event m_e;
endclass

class Waiter;
  Ev m_h;
  event m_null = null;
  bit m_en = 0;
  int m_wakes[2];

  task automatic wait_h(int n);
    @(m_h.m_e);
    m_wakes[n] += 1;
  endtask

  task automatic wait_iff(int n);
    @(m_h.m_e iff m_en);
    m_wakes[n] += 1;
  endtask

  task automatic wait_null_or_h(int n);
    @(m_null or m_h.m_e);
    m_wakes[n] += 1;
  endtask

  task automatic wait_h_loop(int n);
    forever begin
      @(m_h.m_e);
      m_wakes[n] += 1;
    end
  endtask

  task automatic clear_wakes();
    foreach (m_wakes[i]) m_wakes[i] = 0;
  endtask

  task check();
    Ev a;
    Ev b;
    a = new;
    b = new;
    // Waits started on both sides of a trigger in one time step: only the earlier one wakes
    clear_wakes();
    m_h = a;
    fork
      wait_h(0);
    join_none
    #1;
    fork
      begin
        ->a.m_e;
        wait_h(1);
      end
    join_none
    #1 `checkd(m_wakes[0], 1);
    `checkd(m_wakes[1], 0);
    ->a.m_e;
    #1 `checkd(m_wakes[1], 1);
    // A trigger of an event before a wait reaches it does not wake the wait, as for its twin
    // evaluating its trigger at every trigger evaluation
    clear_wakes();
    m_h = a;
    fork
      wait_h(0);
      wait_null_or_h(1);
    join_none
    #1;
    ->b.m_e;
    #1 m_h = b;
    #1 `checkd(m_wakes[0], 0);
    `checkd(m_wakes[1], 0);
    ->b.m_e;
    #1 `checkd(m_wakes[0], 1);
    `checkd(m_wakes[1], 1);
    // Also as a nonblocking trigger
    clear_wakes();
    m_h = b;
    fork
      wait_h(0);
    join_none
    #1;
    ->>a.m_e;
    #1 m_h = a;
    #1 `checkd(m_wakes[0], 0);
    ->>a.m_e;
    #1 `checkd(m_wakes[0], 1);
    // A trigger while the 'iff' condition is false does not wake the wait later
    clear_wakes();
    m_h = a;
    m_en = 0;
    fork
      wait_iff(0);
    join_none
    #1;
    ->a.m_e;
    #1 m_en = 1;
    #1 `checkd(m_wakes[0], 0);
    ->a.m_e;
    #1 `checkd(m_wakes[0], 1);
    // A trigger of a null event does not wake a wait on it
    clear_wakes();
    m_h = a;
    fork
      wait_null_or_h(0);
    join_none
    #1;
    ->m_null;
    #1 `checkd(m_wakes[0], 0);
    ->a.m_e;
    #1 `checkd(m_wakes[0], 1);
    // A trigger of an event copied with its object wakes a wait that then reaches the copy
    clear_wakes();
    m_h = a;
    fork
      wait_null_or_h(0);
    join_none
    #1 begin
      Ev c;
      ->b.m_e;
      c = new b;
      m_h = c;
    end
    #1 `checkd(m_wakes[0], 1);
    // A wait wakes at each trigger, while it reaches the same event
    clear_wakes();
    m_h = b;
    fork
      wait_h_loop(0);
    join_none
    for (int i = 1; i <= 5; ++i) begin
      #1;
      ->b.m_e;
      #1 `checkd(m_wakes[0], i);
    end
  endtask
endclass

// A trigger by the condition of a wait, while waits evaluate their triggers, wakes each wait on
// the event that started before it, whichever started first, also when the condition is false
class Forwarder;
  event m_e;
  event m_never;
  bit m_armed = 0;
  bit m_result = 0;  // What the condition is when it triggers
  bit m_en = 0;
  int m_consumed = -1;  // Time the waits woke
  int m_produced = -1;

  function automatic bit forward();
    if (!m_armed) return 0;
    m_armed = 0;
    ->m_e;
    return m_result;
  endfunction

  task automatic consume();
    @(m_e or m_never);
    m_consumed = int'($time);
  endtask

  task automatic consume_iff();
    @(m_e iff m_en);
    m_consumed = int'($time);
  endtask

  task automatic produce();
    // verilator lint_off SIDEEFFECT
    wait (forward());
    // verilator lint_on SIDEEFFECT
    m_produced = int'($time);
    m_en = 1;
  endtask

  task check();
    for (int order = 0; order < 2; ++order) begin
      for (int result = 0; result < 2; ++result) begin
        int armedAt;
        m_consumed = -1;
        m_produced = -1;
        m_result = 1'(result);
        fork
          if (order == 0) consume();
          else produce();
        join_none
        #1;
        fork
          if (order == 0) produce();
          else consume();
        join_none
        #3;
        armedAt = int'($time);
        m_armed = 1;
        #1 `checkd(m_consumed, armedAt);
        `checkd(m_produced, result != 0 ? armedAt : -1);
        disable fork;
      end
    end
    // A wait whose 'iff' is false at such a trigger does not wake on it once true
    m_consumed = -1;
    m_produced = -1;
    m_result = 1;
    m_en = 0;
    fork
      consume_iff();
      produce();
    join_none
    #1 m_armed = 1;
    #1 `checkd(m_produced, int'($time) - 1);
    `checkd(m_consumed, -1);
    ->m_e;
    #1 `checkd(m_consumed, int'($time) - 1);
  endtask
endclass

// Likewise for a wait on an element of an array selected by a variable
class ArrayWaiter;
  event m_evs[3];
  int m_idx = 0;
  bit m_en = 0;
  int m_wakes[4];

  task automatic wait_sel(int n);
    @(m_evs[m_idx]);
    m_wakes[n] += 1;
  endtask

  task automatic wait_iff(int n);
    @(m_evs[m_idx] iff m_en);
    m_wakes[n] += 1;
  endtask

  task automatic wait_sel_loop(int n);
    forever begin
      @(m_evs[m_idx]);
      m_wakes[n] += 1;
    end
  endtask

  task automatic clear_wakes();
    foreach (m_wakes[i]) m_wakes[i] = 0;
  endtask

  task check();
    // Waits started on both sides of a trigger in one time step: only the earlier one wakes
    clear_wakes();
    m_idx = 0;
    fork
      wait_sel(0);
    join_none
    #1;
    fork
      begin
        ->m_evs[0];
        wait_sel(1);
      end
    join_none
    #1 `checkd(m_wakes[0], 1);
    `checkd(m_wakes[1], 0);
    ->m_evs[0];
    #1 `checkd(m_wakes[1], 1);
    // A trigger of an event before a wait selects it does not wake the wait
    clear_wakes();
    m_idx = 0;
    fork
      wait_sel(0);
    join_none
    #1;
    ->m_evs[1];
    #1 m_idx = 1;
    #1 `checkd(m_wakes[0], 0);
    ->m_evs[1];
    #1 `checkd(m_wakes[0], 1);
    // Also as a nonblocking trigger
    clear_wakes();
    m_idx = 0;
    fork
      wait_sel(0);
    join_none
    #1;
    ->>m_evs[2];
    #1 m_idx = 2;
    #1 `checkd(m_wakes[0], 0);
    ->>m_evs[2];
    #1 `checkd(m_wakes[0], 1);
    // A trigger while the 'iff' condition is false does not wake the wait later
    clear_wakes();
    m_idx = 1;
    m_en = 0;
    fork
      wait_iff(0);
    join_none
    #1;
    ->m_evs[1];
    #1 m_en = 1;
    #1 `checkd(m_wakes[0], 0);
    ->m_evs[1];
    #1 `checkd(m_wakes[0], 1);
    // A wait on a selected event wakes at each trigger, while the selection stays the same
    clear_wakes();
    m_idx = 2;
    fork
      wait_sel_loop(0);
    join_none
    for (int i = 1; i <= 5; ++i) begin
      #1;
      ->m_evs[2];
      #1 `checkd(m_wakes[0], i);
    end
  endtask
endclass

// Triggers of one event by processes that may run in parallel each wake a wait on it
class Racer;
  Ev m_h;
  event m_never;
  int m_wakes = 0;

  task automatic watch();
    forever begin
      @(m_h.m_e or m_never);
      m_wakes += 1;
    end
  endtask
endclass

module t;
  // Two processes trigger one event at each clock edge, and a wait on it wakes once each
  logic clk = 1'b0;
  always #5 clk = ~clk;
  Racer r = new;
  Ev h1;
  Ev h2;
  int edges = 0;
  int fires[2];
  bit race_done = 0;
  always @(posedge clk) begin
    if (edges < 10) begin
      ->h1.m_e;
      fires[0] <= fires[0] + 1;
    end
  end
  always @(posedge clk) begin
    if (edges < 10) begin
      ->h2.m_e;
      fires[1] <= fires[1] + 1;
    end
  end
  always @(negedge clk) edges <= edges + 1;
  initial begin
    r.m_h = new;
    h1 = r.m_h;
    h2 = r.m_h;
    fork
      r.watch();
    join_none
    wait (edges == 12);
    `checkd(fires[0], 10);
    `checkd(fires[1], 10);
    `checkd(r.m_wakes, 10);
    race_done = 1;
  end

  initial begin
    Waiter w;
    w = new;
    w.check();
    begin
      Forwarder f;
      f = new;
      f.check();
    end
    begin
      ArrayWaiter aw;
      aw = new;
      aw.check();
    end
    wait (race_done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
