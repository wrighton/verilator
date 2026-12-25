// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

class Cls;
  int m_a = 0;
  task spawn(int value);
    fork
      m_a = value;
    join_none
  endtask
endclass

// An 'always @*' that forks without a delay runs once per change of what it reads (IEEE 1800-2023
// 9.4.2.2)
module t;
  int in = 0;

  // Test: join_none
  int a_none;
  int b_none;
  always @* begin
    b_none = in + 1;
    fork
      a_none = in;
    join_none
  end

  // Test: join_none in a branch, with several processes
  int a_if;
  int b_if;
  always @* begin
    if (in > 2) begin
      fork
        a_if = in;
        b_if = in + 1;
      join_none
    end
    else a_if = 9;
  end

  // Test: join_none in a task, and in a method
  int a_task;
  int b_task;
  task spawn;
    fork
      a_task = in;
    join_none
  endtask
  always @* begin
    b_task = in + 1;
    spawn();
  end

  Cls c = new;
  int b_method;
  always @* begin
    b_method = in + 1;
    c.spawn(in);
  end

  // Test: disable fork ends the process before it runs (IEEE 1800-2023 9.3.2, 9.6.3)
  int a_disable = 7;
  int b_disable;
  always @* begin
    b_disable = in + 1;
    fork
      a_disable = in;
    join_none
    disable fork;
  end

  int a_disable_task = 7;
  int b_disable_task;
  task spawn_disable;
    fork
      a_disable_task = in;
    join_none
    disable fork;
  endtask
  always @* begin
    b_disable_task = in + 1;
    spawn_disable();
  end

  // Test: a fork that is not reached, in logic reading what no event control can wait for
  int q[$];
  bit never = 0;
  int b_queue;
  always @* begin
    b_queue = in + q.size();
    if (never)
      fork
        b_queue = 0;
      join_none
  end

  initial begin
    #1;
    for (int i = 5; i > 0; i -= 4) begin
      in = i;
      #1;
      `checkd(a_none, i);
      `checkd(b_none, i + 1);
      `checkd(a_if, i > 2 ? i : 9);
      `checkd(b_if, 6);
      `checkd(a_task, i);
      `checkd(b_task, i + 1);
      `checkd(c.m_a, i);
      `checkd(b_method, i + 1);
      `checkd(a_disable, 7);
      `checkd(b_disable, i + 1);
      `checkd(a_disable_task, 7);
      `checkd(b_disable_task, i + 1);
      `checkd(b_queue, i);
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
