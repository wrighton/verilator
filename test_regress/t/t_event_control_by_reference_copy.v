// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Waits on the clocking block event of an interface selected from a fixed array of virtual
// interface handles, read through '?:' to keep the index in range: the event is read in place
// only while neither its index nor the array can change during the wait

interface bus_if (
    input logic clk
);
  clocking cb @(posedge clk);
  endclocking
endinterface

class Cfg;
  int m_k;
endclass

class Waiter;
  virtual bus_if m_vifs[2];
  event m_evs[2];
  int m_k;
  int m_n;
  task wait_argument(int k);
    forever begin
      @(m_vifs[k].cb);  // Read in place
      ++m_n;
    end
  endtask
  task wait_written(int k);
    k = k ^ 1;
    forever begin
      @(m_vifs[k].cb);  // Read through a copy: the argument is written
      ++m_n;
    end
  endtask
  task wait_array_written(int k);
    m_vifs[1] = m_vifs[0];
    forever begin
      @(m_vifs[k].cb);  // Read through a copy: the array is written
      ++m_n;
    end
  endtask
  task wait_argument_member(Cfg c);
    forever begin
      @(m_vifs[c.m_k].cb);  // Read through a copy: the member may change while waiting
      ++m_n;
    end
  endtask
  task wait_event_element(int k);
    forever begin
      @(m_evs[k]);  // Read through a copy: an event of an array, not of an interface
      ++m_n;
    end
  endtask
  task wait_member();
    forever begin
      @(m_vifs[m_k].cb);  // Read through a copy: a member may change while waiting
      ++m_n;
    end
  endtask
endclass

module t;
  logic clk = 1'b0;
  bus_if b (clk);
  initial begin
    automatic Waiter w = new;
    automatic Cfg c = new;
    w.m_vifs[0] = b;
    w.m_vifs[1] = b;
    fork
      w.wait_argument(1);
      w.wait_written(1);
      w.wait_array_written(1);
      w.wait_member();
      w.wait_argument_member(c);
      w.wait_event_element(1);
    join_none
  end
endmodule
