// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Behavior of Verilator, not portable: a read out of range of a dynamic array or a queue of
// virtual interface handles gives null (the default of the element type, IEEE 1800-2023 7.4.6),
// and a wait through a null handle is not woken until the handle is set again. A class process
// waits on the clocking block event of the element its index selects, with a twin waiting also
// on an event never fired, which evaluates its trigger at every trigger evaluation: both must
// wake at the same times while the element goes out of range and back.

interface bus_if (
    input logic clk
);
  clocking cb @(posedge clk);
  endclocking
endinterface

module t;
  logic clk_a = 1'b0;
  logic clk_b = 1'b0;
  always #5 clk_a = ~clk_a;
  always #7 clk_b = ~clk_b;
  bus_if ia (clk_a);
  bus_if ib (clk_b);
  event never;  // Never fired

  class Waiter;
    virtual bus_if m_dyn[];
    virtual bus_if m_q[$];
    int m_log[2][$];
    task run_dyn(int f);
      forever begin
        if (f == 0) @(m_dyn[1].cb);
        else @(m_dyn[1].cb or never);
        m_log[f].push_back(int'($time));
      end
    endtask
    task run_queue(int f);
      forever begin
        if (f == 0) @(m_q[1].cb);
        else @(m_q[1].cb or never);
        m_log[f].push_back(int'($time));
      end
    endtask
    function void check();
      `checkd(m_log[0].size(), m_log[1].size());
      foreach (m_log[0][i]) `checkd(m_log[0][i], m_log[1][i]);
    endfunction
  endclass

  Waiter wd, wq;
  initial begin
    wd = new;
    wq = new;
    wd.m_dyn = new[2];
    wd.m_dyn[0] = ia;
    wd.m_dyn[1] = ib;
    wq.m_q.push_back(ia);
    wq.m_q.push_back(ib);
    for (int f = 0; f < 2; ++f) begin
      fork
        automatic int ff = f;
        wd.run_dyn(ff);
        wq.run_queue(ff);
      join_none
    end
    #30 wd.m_dyn = new[1](wd.m_dyn);  // Out of range: no wakes
    void'(wq.m_q.pop_back());
    #40 wd.m_dyn = new[2](wd.m_dyn);
    wd.m_dyn[1] = ia;
    wq.m_q.push_back(ia);
    #40;
    wd.check();
    wq.check();
    foreach (wd.m_log[0][i]) `checkd(wd.m_log[0][i] < 30 || wd.m_log[0][i] >= 70, 1);
    foreach (wq.m_log[0][i]) `checkd(wq.m_log[0][i] < 30 || wq.m_log[0][i] >= 70, 1);
    `checkd(wd.m_log[0].size() > 3, 1);
    `checkd(wq.m_log[0].size() > 3, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
