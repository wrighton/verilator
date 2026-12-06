// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Waits on clocking block events of interfaces selected from arrays of virtual interface
// handles that evaluate their triggers at every trigger evaluation

interface bus_if (
    input logic clk
);
  clocking cb @(posedge clk);
  endclocking
endinterface

class Node;
  Node next[2];
  virtual bus_if m_vif;
endclass

class Waiter;
  Node m_node;
  virtual bus_if m_fixed[2];
  virtual bus_if m_nba[2];
  virtual bus_if m_dyn[];
  int m_k;
  int m_nba_k;
  int m_n;
  function virtual bus_if get_vif();
    return m_fixed[0];
  endfunction
  task run_fixed(int k);
    forever begin
      @(m_fixed[k].cb);  // Read through V3Unknown's '?:'
      ++m_n;
    end
  endtask
  task run_function();
    forever begin
      @(get_vif().cb);
      ++m_n;
    end
  endtask
  task run_nba();
    forever begin
      @(m_nba[0].cb);
      ++m_n;
    end
  endtask
  task run_nba_index();
    forever begin
      @(m_dyn[m_nba_k].cb);
      ++m_n;
    end
  endtask
  task run_chain();
    forever begin
      // Through 8 elements of arrays of handles, so a chain of more than 16 handles
      @(m_node.next[0].next[0].next[0].next[0].next[0].next[0].next[0].next[0].m_vif.cb);
      ++m_n;
    end
  endtask
  task run_time_index();
    forever begin
      @(m_dyn[int'($time>=10)].cb);  // The index changes with no write of a variable
      ++m_n;
    end
  endtask
endclass

module t;
  logic clk = 1'b0;
  bus_if b (clk);
  initial begin
    automatic Waiter w = new;
    w.m_nba[0] <= b;
    w.m_nba_k <= 0;
    fork
      w.run_fixed(0);
      w.run_function();
      w.run_nba();
      w.run_nba_index();
      w.run_time_index();
      w.run_chain();
    join_none
  end
endmodule
