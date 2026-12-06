// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// With --x-initial-edge, a static process sees the edge from X of a variable initialized to 1,
// and a class process waiting on the same edge from time 0 does not, but both see a real edge
// later in the time slot of time 0, and the later ones, also when the trigger evaluations of the
// class process are skipped while the variable keeps its value

interface bus_if;
  logic sig = 1'b1;
  logic other = 1'b0;
endinterface

class Waiter;
  virtual bus_if m_vif;
  int m_hits;
  int m_times[$];
  task run();
    forever begin
      @(posedge m_vif.sig);
      ++m_hits;
      m_times.push_back(int'($time));
    end
  endtask
endclass

module t;
  bus_if b ();
  int static_hits = 0;
  always @(posedge b.sig) ++static_hits;

  initial begin
    automatic Waiter w = new;
    w.m_vif = b;
    fork
      w.run();
    join_none
    // No edge from X for the class process, then a real edge in the time slot of time 0
    #0 `checkd(w.m_hits, 0);
    b.sig = 1'b0;
    #0 b.sig = 1'b1;
    #0 `checkd(w.m_hits, 1);
    // Trigger evaluations while the edge's variable keeps its value
    repeat (20) #1 b.other = !b.other;
    b.sig = 1'b0;
    #1 b.sig = 1'b1;
    repeat (20) #1 b.other = !b.other;
    #1 b.sig = 1'b0;
    #1 b.sig = 1'b1;
    #1;
    `checkd(static_hits, 4);
    `checkd(w.m_hits, 3);
    `checkd(w.m_times[0], 0);
    `checkd(w.m_times[1], 21);
    `checkd(w.m_times[2], 43);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
