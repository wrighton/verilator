// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Processes waiting on clocking block events of interfaces selected from an array of virtual
// interface handles by an argument, half on an interface whose clock never changes: only the
// processes whose event fires evaluate their triggers

import "DPI-C" function int evaluated_count();

interface bus_if (
    input logic clk
);
  clocking cb @(posedge clk);
  endclocking
endinterface

class Waiter;
  virtual bus_if m_vifs[];
  int m_hits;
  task run(int k);
    forever begin
      @(m_vifs[k].cb);
      ++m_hits;
    end
  endtask
endclass

module t;
  localparam int WAITERS = 200;
  localparam int STEPS = 50;

  logic clk = 1'b0;
  logic idle_clk = 1'b0;
  bus_if busy (clk);
  bus_if idle (idle_clk);
  Waiter ws[WAITERS];
  int evaluated;

  initial begin
    foreach (ws[i]) begin
      ws[i] = new;
      ws[i].m_vifs = new[2];
      ws[i].m_vifs[0] = busy;
      ws[i].m_vifs[1] = idle;
    end
    foreach (ws[i]) begin
      fork
        automatic int ii = i;
        ws[ii].run(ii % 2);
      join_none
    end
    #1;
    evaluated = evaluated_count();
    repeat (STEPS) begin
      #1 clk = 1'b1;
      #1 clk = 1'b0;
    end
    #1;
    foreach (ws[i]) `checkd(ws[i].m_hits, i % 2 == 0 ? STEPS : 0);
    // Each fire evaluates the triggers of the processes waiting on it only
    `checkd(evaluated_count() - evaluated, WAITERS / 2 * STEPS);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
