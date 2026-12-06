// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Class processes waiting on the clocking block event of an interface selected from a fixed array
// of virtual interface handles by a variable index, which is read through '?:' to keep the index
// in range: each wakes at each edge of the clock of the interface selected, and a wait starting
// in the time step of an edge waits for the next one (IEEE 1800-2023 9.4.2)

interface bus_if (
    input logic clk
);
  clocking cb @(posedge clk);
  endclocking
endinterface

class Waiter;
  virtual bus_if m_vifs[2];
  int m_times[$];
  int m_late[$];
  int m_forked[$];
`ifdef ASSIGN
  // Events assigned somewhere in the design share their state when copied
  event m_a, m_b;
  function void alias_events();
    m_a = m_b;
  endfunction
`endif
  task wait_vif(int k);
    forever begin
      @(m_vifs[k].cb);
      m_times.push_back(int'($time));
    end
  endtask
  // The second wait starts in the time step of the edge the first one woke at
  task wait_late(int k);
    repeat (2) begin
      @(m_vifs[k].cb);
      @(m_vifs[k].cb);
      m_late.push_back(int'($time));
    end
  endtask
  // In a branch of a fork, which reads the argument of the task
  task wait_forked(int k);
    fork
      forever begin
        @(m_vifs[k].cb);
        m_forked.push_back(int'($time));
      end
    join
  endtask
endclass

module t;
  logic clk0 = 1'b0;
  logic clk1 = 1'b0;
  always #5 clk0 = ~clk0;  // Edges at 5, 15, 25, ...
  always #7 clk1 = ~clk1;  // Edges at 7, 21, 35, ...
  bus_if b0 (clk0);
  bus_if b1 (clk1);

  initial begin
    automatic Waiter w0 = new;
    automatic Waiter w1 = new;
    w0.m_vifs[0] = b0;
    w0.m_vifs[1] = b1;
    w1.m_vifs = w0.m_vifs;
`ifdef ASSIGN
    w0.alias_events();
`endif
    fork
      w0.wait_vif(1);
      w1.wait_vif(0);
      w0.wait_late(1);
      w1.wait_forked(1);
    join_none
    #60;
    `checkd(w0.m_times.size(), 4);
    foreach (w0.m_times[i]) `checkd(w0.m_times[i], 7 + 14 * i);
    `checkd(w1.m_times.size(), 6);
    foreach (w1.m_times[i]) `checkd(w1.m_times[i], 5 + 10 * i);
    `checkd(w0.m_late.size(), 2);
    `checkd(w0.m_late[0], 21);
    `checkd(w0.m_late[1], 49);
    `checkd(w1.m_forked.size(), 4);
    foreach (w1.m_forked[i]) `checkd(w1.m_forked[i], 7 + 14 * i);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
