// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A monitor process per element of an array of an interface, each waiting on its element through
// a virtual interface: a change of an element only evaluates the trigger of its own process

`ifdef VERILATOR
import "DPI-C" function int evaluated_count();
import "DPI-C" function int watched_count();
`else
function automatic int evaluated_count();
  return 0;
endfunction
function automatic int watched_count();
  return 0;
endfunction
`endif

interface q_if;
  logic rst[256];
endinterface

class Mon;
  virtual q_if vif;
  int hits[256];
  task run();
    for (int q = 0; q < 256; ++q) begin
      automatic int qid = q;
      fork
        forever begin
          wait (vif.rst[qid]);
          ++hits[qid];
          wait (!vif.rst[qid]);
        end
      join_none
    end
  endtask
endclass

// Waits ending as often as their values change, which keep evaluating their triggers rather than
// watching their values anew at each wait
class Churn;
  virtual q_if vif;
  int hits[16];
  task run();
    for (int q = 0; q < 16; ++q) begin
      automatic int qid = q;
      fork
        repeat (20) begin
          wait (vif.rst[qid]);
          ++hits[qid];
          wait (!vif.rst[qid]);
        end
      join_none
    end
  endtask
endclass

// Waits each in a process started for it, as one per transaction, which share evaluating their
// triggers once their values change soon after they start
class Txn;
  virtual q_if vif;
  int hits = 0;
  task automatic one(int q);
    wait (vif.rst[q]);
    ++hits;
  endtask
endclass

module t;
  localparam int STEPS = 50;

  q_if i ();
  Mon m;
  int evaluated;

  q_if c ();
  Churn ch;

  q_if x ();
  Txn tx;

  task automatic txns();
    automatic int watched;
    foreach (x.rst[k]) x.rst[k] = 0;
    tx = new;
    tx.vif = x;
    watched = watched_count();
    repeat (20) begin
      for (int q = 0; q < 16; ++q) begin
        fork
          automatic int qid = q;
          tx.one(qid);
        join_none
      end
      #1 foreach (x.rst[k]) x.rst[k] = 1;
      #1 foreach (x.rst[k]) x.rst[k] = 0;
      #1;
    end
    `checkd(tx.hits, 20 * 16);
    // The waits of the first processes watch their values, which change soon after, so the
    // waits of the next processes evaluate their triggers
`ifdef VERILATOR
    if (watched_count() - watched > 16) begin
      $write("%%Error: watched %0d times\n", watched_count() - watched);
      `stop;
    end
`endif
  endtask

  task automatic churn();
    automatic int watched;
    foreach (c.rst[k]) c.rst[k] = 0;
    ch = new;
    ch.vif = c;
    ch.run();
    #1;
    watched = watched_count();
    repeat (20) begin
      #2 foreach (c.rst[k]) c.rst[k] = 1;
      #2 foreach (c.rst[k]) c.rst[k] = 0;
    end
    #1;
    foreach (ch.hits[k]) `checkd(ch.hits[k], 20);
    // Each of the two waits of a process watches its value once, then its value changing soon
    // after makes it evaluate its trigger at each evaluation, as the next waits there do
`ifdef VERILATOR
    if (watched_count() - watched > 2 * 16) begin
      $write("%%Error: watched %0d times\n", watched_count() - watched);
      `stop;
    end
`endif
  endtask

  initial begin
    foreach (i.rst[k]) i.rst[k] = 0;
    m = new;
    m.vif = i;
    m.run();
    #1;
    evaluated = evaluated_count();
    for (int s = 0; s < STEPS; ++s) begin
      #1 i.rst[s*5] = 1;
      #1 i.rst[s*5] = 0;
    end
    #1;
    foreach (m.hits[k]) `checkd(m.hits[k], (k % 5 == 0 && k < STEPS * 5) ? 1 : 0);
    // Each change evaluates the trigger of the process of the element changed, and its next wait
    // evaluates its trigger once before waiting on the element again, but for the processes after
    // the first, whose next waits evaluate their triggers until their elements change back, as
    // that of the first did as soon after it started
`ifdef VERILATOR
    `checkd(evaluated_count() - evaluated, 4 * STEPS + 2 * (STEPS - 1));
`endif
    churn();
    txns();
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
