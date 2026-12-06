// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Waits on a conditional of events with a four-state condition, which is an event as with a
// two-state condition, so each waits for the event selected to be triggered (IEEE 1800-2023
// 9.4.2), in a process of a module and in a task of a class

class Waiter;
  event m_a, m_b;
  logic m_sel;
  int m_time = -1;
  task wait_once();
    @(m_sel ? m_a : m_b);
    m_time = int'($time);
  endtask
endclass

module t;
  event ea, eb;
  logic sel = 1'b1;
  logic [1:0] sels = 2'b10;
  int t_sel = -1;
  int t_bit = -1;

  initial begin
    automatic Waiter w = new;
    w.m_sel = 1'b0;
    fork
      begin
        @(sel ? ea : eb);
        t_sel = int'($time);
      end
      begin
        @(sels[0] ? ea : eb);
        t_bit = int'($time);
      end
      w.wait_once();
    join_none
    #1 ->eb;  // Wakes the wait on sels[0], which selects eb
    #1 ->ea;  // Wakes the wait on sel
    #1 ->w.m_a;  // Not selected
    #1 ->w.m_b;
    #1;
    `checkd(t_sel, 2);
    `checkd(t_bit, 1);
    `checkd(w.m_time, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
