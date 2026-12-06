// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A chain of processes, each waiting on an event of an object through a handle, then firing the
// event of the next object through a handle, as in handshakes: each wake costs another trigger
// evaluation, and only the woken process evaluates its trigger then

`ifdef VERILATOR
import "DPI-C" function int evaluated_count();
`else
function automatic int evaluated_count();
  return 0;
endfunction
`endif

class Obj;
  event ev;
endclass

class Waiter;
  Obj m_obj;
  Waiter m_next;
  int m_hits;
  function new();
    m_obj = new;
  endfunction
  task run();
    forever begin
      @(m_obj.ev);
      ++m_hits;
      if (m_next != null) ->m_next.m_obj.ev;
    end
  endtask
endclass

module t;
  localparam int WAITERS = 200;
  localparam int STEPS = 50;

  Waiter ws[WAITERS];
  int evaluated;

  initial begin
    foreach (ws[i]) ws[i] = new;
    for (int i = 0; i + 1 < WAITERS; ++i) ws[i].m_next = ws[i+1];
    foreach (ws[i]) begin
      fork
        automatic int ii = i;
        ws[ii].run();
      join_none
    end
    #1;
    evaluated = evaluated_count();
    repeat (STEPS) #1 ->ws[0].m_obj.ev;
    #1;
    foreach (ws[i]) `checkd(ws[i].m_hits, STEPS);
    // Each wake evaluates the trigger of the woken process only
`ifdef VERILATOR
    `checkd(evaluated_count() - evaluated, WAITERS * STEPS);
`endif
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
