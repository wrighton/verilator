// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Class processes waiting on clocking block events of interfaces selected from arrays of
// virtual interface handles. Each wait has a twin waiting also on an event never fired, which
// evaluates its trigger at every trigger evaluation: both must wake at the same times, also when
// the arrays, their elements or the indices change.

interface bus_if (
    input logic clk
);
  logic [6:0] data = 7'h11;
  logic valid = 1'b0;
  clocking cb @(posedge clk);
    input data;
    input valid;
  endclocking
  always @(negedge clk) begin
    data <= data * 7'd5 + 7'd3;
    valid <= data[1] ^ data[4];
  end
endinterface

class Db;
  static virtual bus_if s_vifs[3];
  // As uvm_config_db::get(), writing an element through an output argument
  static function bit get(int i, output virtual bus_if vif);
    vif = s_vifs[i];
    return vif != null;
  endfunction
endclass

module t;
  logic clk_a = 1'b0;
  logic clk_b = 1'b0;
  logic clk_c = 1'b0;
  always #5 clk_a = ~clk_a;
  always #7 clk_b = ~clk_b;
  always #3 clk_c = ~clk_c;
  bus_if ia (clk_a);
  bus_if ib (clk_b);
  bus_if ic (clk_c);
  event never;  // Never fired

  function automatic int record(virtual bus_if vif);
    return int'($time) * 1000 + (vif == null ? 999 : int'(vif.cb.data));
  endfunction
  function automatic void check_twins(int a[$], int b[$]);
    `checkd(a.size(), b.size());
    foreach (a[i]) `checkd(a[i], b[i]);
  endfunction

  class Waiter;
    virtual bus_if m_dyn[];
    virtual bus_if m_q[$];
    virtual bus_if m_fixed[2];
    int m_k;
    bit m_en;
    int m_log[2][$];
    task run_dyn(int f, int k, int n);
      repeat (n) begin
        if (f == 0) @(m_dyn[k].cb);
        else @(m_dyn[k].cb or never);
        m_log[f].push_back(record(m_dyn[k]));
      end
    endtask
    task run_dyn_iff(int f, int k, int n);
      repeat (n) begin
        if (f == 0) @(m_dyn[k].cb iff m_dyn[k].cb.valid);
        else @(m_dyn[k].cb iff m_dyn[k].cb.valid or never);
        m_log[f].push_back(record(m_dyn[k]));
      end
    endtask
    task run_member_index(int f, int n);
      repeat (n) begin
        if (f == 0) @(m_dyn[m_k].cb);
        else @(m_dyn[m_k].cb or never);
        m_log[f].push_back(record(m_dyn[m_k]));
      end
    endtask
    task run_queue(int f, int n);
      repeat (n) begin
        if (f == 0) @(m_q[1].cb);
        else @(m_q[1].cb or never);
        m_log[f].push_back(record(m_q[1]));
      end
    endtask
    task run_fixed(int f, int n);
      repeat (n) begin
        if (f == 0) @(m_fixed[1].cb);
        else @(m_fixed[1].cb or never);
        m_log[f].push_back(record(m_fixed[1]));
      end
    endtask
    // As a coverage monitor: forked processes waiting through an element selected by an argument
    task run_forked(int k, int n);
      fork
        repeat (n) begin
          @(m_dyn[k].cb);
          m_log[0].push_back(record(m_dyn[k]));
        end
        repeat (n) begin
          @(m_dyn[k].cb or never);
          m_log[1].push_back(record(m_dyn[k]));
        end
      join_none
    endtask
    function void check();
      check_twins(m_log[0], m_log[1]);
    endfunction
  endclass

  // Elements read through an argument, a member and a forked process's copy of an argument,
  // with an 'iff', changing while waiting: the element, as a config_db-like getter writes it,
  // the whole array, and the index
  Waiter wd, wi, wm, wf;
  initial begin : g_dyn
    Db::s_vifs[0] = ib;
    Db::s_vifs[1] = ic;
    Db::s_vifs[2] = ia;
    wd = new;
    wi = new;
    wm = new;
    wf = new;
    wd.m_dyn = new[2];
    wd.m_dyn[0] = ia;
    wd.m_dyn[1] = ib;
    wi.m_dyn = wd.m_dyn;
    wm.m_dyn = wd.m_dyn;
    wf.m_dyn = wd.m_dyn;
    wm.m_k = 0;
    for (int f = 0; f < 2; ++f) begin
      fork
        automatic int ff = f;
        wd.run_dyn(ff, 1, 1000);
        wi.run_dyn_iff(ff, 0, 1000);
        wm.run_member_index(ff, 1000);
      join_none
    end
    wf.run_forked(1, 1000);
    #40 void'(Db::get(0, wd.m_dyn[1]));  // Element written through an output argument
    wf.m_dyn[1] = ic;
    #35 wm.m_k = 1;  // At 75, the index
    wi.m_dyn[0] = ic;  // In the time step of an edge of clk_c, with an 'iff'
    #25 wd.m_dyn = new[3](wd.m_dyn);  // At 100, renewed
    wf.m_dyn = new[3](wf.m_dyn);
    wf.m_dyn[1] = ia;
    #30 wd.m_dyn = new[2](wd.m_dyn);
    wd.m_dyn[1] = ic;
    wm.m_dyn[1] = ia;
    wm.m_dyn[1] = ib;  // Written twice in one time step
    #60;
    wd.check();
    wi.check();
    wm.check();
    wf.check();
    `checkd(wd.m_log[0].size() > 3, 1);
    `checkd(wi.m_log[0].size() > 3, 1);
    `checkd(wm.m_log[0].size() > 3, 1);
    `checkd(wf.m_log[0].size() > 3, 1);
  end

  // A queue element, which pushes, pops and writes of the element change, and a fixed array
  // element by a constant index
  Waiter wq, wx;
  initial begin : g_queue
    wq = new;
    wx = new;
    wq.m_q.push_back(ia);
    wq.m_q.push_back(ib);
    wx.m_fixed[1] = ic;
    for (int f = 0; f < 2; ++f) begin
      fork
        automatic int ff = f;
        wq.run_queue(ff, 1000);
        wx.run_fixed(ff, 1000);
      join_none
    end
    #33 wq.m_q.push_front(ic);  // m_q[1] is now ia
    #40 void'(wq.m_q.pop_front());  // m_q[1] is ib again
    #20 wq.m_q.push_back(ic);
    wq.m_q[1] = ia;  // An element written
    wx.m_fixed[1] = ia;
    #40 wx.m_fixed = '{ib, ib};
    #57;
    wq.check();
    wx.check();
    `checkd(wq.m_log[0].size() > 3, 1);
    `checkd(wx.m_log[0].size() > 3, 1);
  end

  // A nonblocking write of an element, after which waits through the array evaluate their
  // triggers always
  class NbaWaiter;
    virtual bus_if m_vifs[2];
    int m_log[2][$];
    task run(int f, int n);
      repeat (n) begin
        if (f == 0) @(m_vifs[0].cb);
        else @(m_vifs[0].cb or never);
        m_log[f].push_back(record(m_vifs[0]));
      end
    endtask
  endclass
  NbaWaiter wn;
  initial begin : g_nba
    wn = new;
    wn.m_vifs[0] = ia;
    for (int f = 0; f < 2; ++f) begin
      fork
        automatic int ff = f;
        wn.run(ff, 1000);
      join_none
    end
    #45 wn.m_vifs[0] <= ib;
    #50;
    check_twins(wn.m_log[0], wn.m_log[1]);
    `checkd(wn.m_log[0].size() > 3, 1);
  end

  initial begin
    #300;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
