// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Program threads with the reactive region set: the design sees the edges of a
// pulse program threads write around a #0, a Re-NBA update waits for pending
// program threads, a #0 of a program thread and one of an assertion action
// resume in turn, after the processes programs fork start, and a program
// thread waiting on a semaphore or a mailbox resumes in the Reactive region
// (IEEE 1800-2023 4.4.2.7, 4.4.2.8, 4.5, 9.3.2, 24.3.1)

interface pulse_if;
  bit x;
endinterface

program pulse_prog (pulse_if b);
  // Test: a pulse of program writes around #0 is seen by the design
  initial begin
    #1;
    b.x = 1;
    #0;
    b.x = 0;
    // Keep the programs, and so the simulation, running past the final checks
    #20;
  end
endprogram

interface renba_if;
  bit clk;
  bit x;
  bit ready;
  bit forked;
endinterface

program renba_prog (renba_if b);
  // Test: the Re-NBA update of an assertion action follows the program's #0
  initial begin
    @(posedge b.clk);
    #0;
    `checkd(b.x, 0);
    #1;
    `checkd(b.x, 1);
  end
  // Test: a #0 of an assertion action resumes beside the program's #0 continuations
  initial begin
    @(posedge b.clk);
    #0;
    if (!b.ready) #0;
    `checkd(b.ready, 1);
  end
  // Test: a process the program forks starts before the Re-Inactive region
  initial begin
    @(posedge b.clk);
    fork
      b.forked = 1;
    join_none
  end
endprogram

package sem_pkg;
  semaphore s = new(0);
  mailbox #(int) mb = new;
endpackage

interface sem_if;
  bit x;
  bit clk;
  int cnt = 0;
  always #2 clk = ~clk;
  always @(posedge clk) begin
    cnt <= cnt + 1;
    sem_pkg::mb.put(cnt);
  end
endinterface

program sem_prog (sem_if b);
  // Test: a program thread waiting on a semaphore resumes after the NBA updates
  initial begin
    sem_pkg::s.get();
    `checkd(b.x, 1);
  end
  // Test: a program thread getting from a mailbox resumes after the NBA updates
  initial begin
    int v;
    repeat (2) begin
      sem_pkg::mb.get(v);
      `checkd(b.cnt, v + 1);
    end
  end
endprogram

module t;
  pulse_if pb ();
  pulse_prog pp (pb);
  int hits = 0;
  always @(posedge pb.x) ++hits;

  renba_if rb ();
  renba_prog rp (rb);
  assert property (@(posedge rb.clk) !rb.x) rb.x <= 1'b1;
  assert property (@(posedge rb.clk) 1'b1) begin
    #0;
    `checkd(rb.forked, 1);
    rb.ready = 1;
  end

  sem_if sb ();
  sem_prog sp (sb);

  initial begin
    #1;
    rb.clk = 1;
    sb.x <= 1;
    sem_pkg::s.put();
    #10;
    `checkd(hits, 1);
    `checkd(rb.x, 1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
