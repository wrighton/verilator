// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Class processes waiting on events of class objects through class handles. Each wait through
// handles has a twin waiting also on an event never fired, which evaluates its trigger at every
// trigger evaluation: both must wake at the same times, also when the handles change, and in the
// order the waits started.

interface bus_if (
    input logic clk
);
  clocking cb @(posedge clk);
  endclocking
endinterface

class Obj;
  int m_id;
  event ev;
  event aev;  // Assigned another event with ASSIGN, so waits on it then evaluate their triggers
`ifdef ASSIGN
  event m_orig;  // The event 'aev' was before
`endif
  Obj m_next;
  function new(int id);
    m_id = id;
  endfunction
endclass

module t;
  event never;  // Never fired
  logic clk = 1'b0;
  always #5 clk = ~clk;
  bus_if b (clk);

  // Wake records: time and the object waited on, so twins must also see the same object
  function automatic int record(Obj o);
    return int'($time) * 1000 + (o == null ? 999 : o.m_id);
  endfunction
  function automatic void check_twins(int a[$], int b[$]);
    `checkd(a.size(), b.size());
    foreach (a[i]) `checkd(a[i], b[i]);
  endfunction
  function automatic int count(int a[$], int rec);
    int n = 0;
    foreach (a[i]) if (a[i] == rec) ++n;
    return n;
  endfunction

  class Waiter;
    Obj m_obj;
    virtual bus_if m_vif;
    bit m_en;
    int m_log[2][$];
    function new(Obj o);
      m_obj = o;
    endfunction
    task run_plain(int f, int n);
      repeat (n) begin
        if (f == 0) @(m_obj.ev);
        else @(m_obj.ev or never);
        m_log[f].push_back(record(m_obj));
      end
    endtask
    task run_iff(int f, int n);
      repeat (n) begin
        if (f == 0) @(m_obj.ev iff m_en);
        else @(m_obj.ev iff m_en or never);
        m_log[f].push_back(record(m_obj));
      end
    endtask
    task run_chain(int f, int n);
      repeat (n) begin
        if (f == 0) @(m_obj.m_next.ev);
        else @(m_obj.m_next.ev or never);
        m_log[f].push_back(record(m_obj.m_next));
      end
    endtask
    task run_repeat(int f, int n);
      repeat (n) begin
        if (f == 0) repeat (2) @(m_obj.ev);
        else repeat (2) @(m_obj.ev or never);
        m_log[f].push_back(record(m_obj));
      end
    endtask
    task run_assigned(int f, int n);
      repeat (n) begin
        if (f == 0) @(m_obj.aev);
        else @(m_obj.aev or never);
        m_log[f].push_back(record(m_obj));
      end
    endtask
    // On a clocking block event and a class event, which evaluates its trigger at every trigger
    // evaluation
    task run_mixed(int f, int n);
      repeat (n) begin
        if (f == 0) @(m_vif.cb or m_obj.ev);
        else @(m_vif.cb or m_obj.ev or never);
        m_log[f].push_back(record(m_obj));
      end
    endtask
    process m_proc[2];
    task run_killable(int f);
      m_proc[f] = process::self();
      if (f == 0) @(m_obj.ev);
      else @(m_obj.ev or never);
      m_log[f].push_back(record(m_obj));
    endtask
    // As uvm_config_db::wait_modified: a new object each time, waited on through a local handle
    Obj m_pool[2][$];
    task run_local(int f, int n);
      repeat (n) begin
        Obj lo;
        lo = new(100 + m_pool[f].size());
        m_pool[f].push_back(lo);
        if (f == 0) @(lo.ev);
        else @(lo.ev or never);
        m_log[f].push_back(record(lo));
      end
    endtask
    function void check();
      check_twins(m_log[0], m_log[1]);
    endfunction
  endclass

  Obj o1, o2, o3;
  initial begin
    o1 = new(1);
    o2 = new(2);
    o3 = new(3);
    o1.m_next = o2;
    o2.m_next = o3;
    o3.m_next = o1;
  end

  // Plain, iff, repeated and chained waits, and a wait on an event maybe assigned another event
  Waiter wp, wi, wr, wc, wa, wx;
  initial begin : g_forms
    #1;
`ifdef ASSIGN
    o3.m_orig = o3.aev;
    o3.aev = o3.ev;  // From here, firing either fires both
`endif
    wp = new(o1);
    wi = new(o2);
    wr = new(o1);
    wc = new(o1);
    wa = new(o3);
    wx = new(o2);
    wx.m_vif = b;
    for (int f = 0; f < 2; ++f) begin
      fork
        automatic int ff = f;
        wp.run_plain(ff, 6);
        wi.run_iff(ff, 3);
        wr.run_repeat(ff, 3);
        wc.run_chain(ff, 5);
        wa.run_assigned(ff, 4);
        wx.run_mixed(ff, 8);
      join_none
    end
    #200;
    `checkd(wp.m_log[0].size(), 6);
    `checkd(wi.m_log[0].size(), 3);
    `checkd(wr.m_log[0].size(), 3);
    `checkd(wc.m_log[0].size(), 5);
    `checkd(wa.m_log[0].size(), 4);
    `checkd(wx.m_log[0].size(), 8);
    wp.check();
    wi.check();
    wr.check();
    wc.check();
    wa.check();
    wx.check();
    // The clock edges and the fires of the event of the object 2
    `checkd(wx.m_log[0][0], 5002);
    `checkd(wx.m_log[0][1], 10002);
    `checkd(wx.m_log[0][2], 13002);
    `checkd(wx.m_log[0][3], 15002);
    `checkd(wx.m_log[0][4], 23002);
    `checkd(wx.m_log[0][5], 25002);
    `checkd(wx.m_log[0][6], 26002);
    `checkd(wx.m_log[0][7], 35002);
    // Assigned before its waits start, firing either event wakes them (IEEE 1800-2023 15.5.5.1)
`ifdef ASSIGN
    `checkd(wa.m_log[0][0], 13003);
    `checkd(wa.m_log[0][1], 26003);
    `checkd(wa.m_log[0][2], 39003);
    `checkd(wa.m_log[0][3], 52003);
`else
    `checkd(wa.m_log[0][0], 13003);
    `checkd(wa.m_log[0][1], 39003);
    `checkd(wa.m_log[0][2], 65003);
    `checkd(wa.m_log[0][3], 91003);
`endif
  end
  always #7 if (wi != null) wi.m_en = !wi.m_en;
  initial begin : g_fire
    for (int i = 0; i < 8; ++i) begin
      #10 ->o1.ev;
      ->o2.ev;
      #3 ->o2.ev;
      // Either event of the object 3, which are one event once assigned
      if (i % 2 == 0) begin
        ->o3.aev;
      end
      else begin
        ->o3.ev;
      end
    end
  end
`ifdef ASSIGN
  // The event 'aev' was before the assignment, which no longer wakes the waits on 'aev'
  initial #20 ->o3.m_orig;
`endif

  // The handle changes while waiting: to another object, to null and back, and to a new object,
  // after which the old one, waited on by nothing else, is freed. A fire wakes the waiter only
  // through the handle it waits through when the event fires. Then fires in the time step of a
  // write of the handle, before and after it.
  Waiter ws;
  initial begin : g_change
    Obj tmp;
    Obj o4;
    tmp = new(7);
    o4 = new(4);
    ws = new(tmp);
    for (int f = 0; f < 2; ++f) begin
      fork
        automatic int ff = f;
        ws.run_plain(ff, 1000);
      join_none
    end
    tmp = null;
    #305 ->ws.m_obj.ev;  // Wakes on the object 7
    #5 ws.m_obj = o2;  // The object 7 is freed
    #5 ->o2.ev;  // Wakes
    #5 ->o1.ev;
    #5 ws.m_obj = o1;
    #5 ->o2.ev;
    #5 ->o1.ev;  // Wakes
    #5 ws.m_obj = null;
    #5 ->o1.ev;
    #5 ws.m_obj = o4;
    #5 ->o4.ev;  // Wakes
    #1;
    `checkd(count(ws.m_log[0], 305007), 1);
    `checkd(count(ws.m_log[0], 315002), 1);
    `checkd(count(ws.m_log[0], 320001), 0);
    `checkd(count(ws.m_log[0], 330002), 0);
    `checkd(count(ws.m_log[0], 335001), 1);
    `checkd(count(ws.m_log[0], 345001), 0);
    `checkd(count(ws.m_log[0], 345999), 0);
    `checkd(count(ws.m_log[0], 355004), 1);
    #5 ->o4.ev;
    ws.m_obj = o1;
    #5 ws.m_obj = o2;
    ->o2.ev;
    #5 ->o2.ev;
    ws.m_obj = null;
    ->o1.ev;
    #10;
    ws.check();
  end

  // A middle handle of a chain changes while waiting, also in the time step of a fire
  Waiter wm;
  initial begin : g_chain_change
    Obj a, b, c;
    #400;
    a = new(10);
    b = new(11);
    c = new(12);
    a.m_next = b;
    wm = new(a);
    for (int f = 0; f < 2; ++f) begin
      fork
        automatic int ff = f;
        wm.run_chain(ff, 1000);
      join_none
    end
    #5 ->b.ev;  // Wakes
    #5 a.m_next = c;
    #5 ->b.ev;
    #5 ->c.ev;  // Wakes
    #5 a.m_next = null;
    #5 a.m_next = b;
    #5 ->b.ev;  // Wakes
    #1;
    `checkd(count(wm.m_log[0], 405011), 1);
    `checkd(count(wm.m_log[0], 415012), 0);
    `checkd(count(wm.m_log[0], 420012), 1);
    `checkd(count(wm.m_log[0], 435011), 1);
    #5 ->b.ev;
    a.m_next = c;
    #5 a.m_next = b;
    ->b.ev;
    #10;
    wm.check();
  end

  // Waits through a local handle on new objects, which a fire of an earlier one does not wake
  Waiter wl;
  initial begin : g_local
    #500;
    wl = new(null);
    for (int f = 0; f < 2; ++f) begin
      fork
        automatic int ff = f;
        wl.run_local(ff, 3);
      join_none
    end
    for (int i = 0; i < 3; ++i) begin
      #5 ->wl.m_pool[0][i].ev;
      ->wl.m_pool[1][i].ev;
      if (i > 0) ->wl.m_pool[0][i-1].ev;
    end
    #10;
    wl.check();
    `checkd(wl.m_log[0].size(), 3);
  end

  // A killed waiter is not woken, and the waiters after it are
  Waiter wk, wo;
  initial begin : g_kill
    Obj k;
    #600;
    k = new(20);
    wk = new(k);
    wo = new(k);
    for (int f = 0; f < 2; ++f) begin
      fork
        automatic int ff = f;
        wk.run_killable(ff);
        wo.run_killable(ff);
      join_none
    end
    #5 wk.m_proc[0].kill();
    wk.m_proc[1].kill();
    #5 ->k.ev;
    #5;
    `checkd(wk.m_log[0].size(), 0);
    `checkd(wk.m_log[1].size(), 0);
    `checkd(wo.m_log[0].size(), 1);
    wo.check();
  end

  // A fire of an event copied with its object, in the time step the handle comes to refer to
  // the copy, wakes the waiter through the copy, as through the original
  Waiter wcopy;
  initial begin : g_copy
    Obj orig;
    Obj other;
    orig = new(8);
    other = new(9);
    wcopy = new(other);
    for (int f = 0; f < 2; ++f) begin
      fork
        automatic int ff = f;
        wcopy.run_plain(ff, 1);
      join_none
    end
    #600 begin
      Obj copy;
      ->orig.ev;
      copy = new orig;
      wcopy.m_obj = copy;
    end
    #1 `checkd(count(wcopy.m_log[0], 600008), 1);
    wcopy.check();
  end

  initial begin
    #700;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
