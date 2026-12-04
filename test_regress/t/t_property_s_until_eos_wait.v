// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// At the end of simulation, where no time passes (IEEE 1800-2023 9.2.3), an action of an attempt
// of s_until pending there runs to its first wait, also in a task it calls, and the actions of the
// other attempts and assertions still run

module t;
  logic clk = 0;
  bit h = 1;
  bit b = 0;
  event ev;
  bit en = 0;
  initial en = 1;

  task automatic waiter();
    #1;
  endtask
  task automatic outer();
    $display("[%0t] outer before", $time);
    inner();
    $display("[%0t] not reached", $time);
  endtask
  class Base;
    virtual task run();
    endtask
  endclass
  class Waiting extends Base;
    virtual task run();
      $display("[%0t] override before", $time);
      #1;
      $display("[%0t] not reached", $time);
    endtask
  endclass
  Waiting waiting = new;
  Base base = waiting;
  task automatic inner();
    $display("[%0t] inner before", $time);
    #1;
    $display("[%0t] not reached", $time);
  endtask

  // verilator lint_off ASSERTEOSDLY
  assert property (@(posedge clk) h s_until b)
  else begin
    $display("[%0t] s_until waiting on an event failed", $time);
    @(ev);
    $display("[%0t] not reached", $time);
  end
  assert property (@(posedge clk) h s_until b)
  else begin
    $display("[%0t] s_until calling a task that waits failed", $time);
    waiter();
    $display("[%0t] not reached", $time);
  end
  // Statements that do not wait run: before a wait in a nested task call, a wait on a true
  // condition, a join_any with a branch that does not wait, and around a join_none fork
  assert property (@(posedge clk) h s_until b)
  else begin
    $display("[%0t] s_until calling a task calling a task that waits failed", $time);
    outer();
    $display("[%0t] not reached", $time);
  end
  assert property (@(posedge clk) h s_until b)
  else begin
    wait (en);
    $display("[%0t] s_until waiting on a true condition failed", $time);
  end
  assert property (@(posedge clk) h s_until b)
  else begin
    fork
      $display("[%0t] s_until with a join_any failed", $time);
      begin
        #1;
        $display("[%0t] not reached", $time);
      end
    join_any
    $display("[%0t] after the join_any", $time);
  end
  assert property (@(posedge clk) h s_until b)
  else begin
    $display("[%0t] s_until with a join_none failed", $time);
    fork
      begin
        $display("[%0t] not reached, the join_none process does not start", $time);
        #1 $display("[%0t] not reached", $time);
      end
    join_none
    $display("[%0t] after the join_none", $time);
  end
  // A wait on a true condition waits in the statement it controls, and an override of a task
  // may wait where the task it calls does not
  assert property (@(posedge clk) h s_until b)
  else begin
    $display("[%0t] s_until with a controlled wait failed", $time);
    // verilator lint_off WAITCONST
    wait (1) #1;
    // verilator lint_on WAITCONST
    $display("[%0t] not reached", $time);
  end
  assert property (@(posedge clk) h s_until b)
  else begin
    $display("[%0t] s_until calling a virtual task failed", $time);
    base.run();
    $display("[%0t] not reached", $time);
  end
  // verilator lint_on ASSERTEOSDLY
  assert property (@(posedge clk) h s_until b)
  else $display("[%0t] s_until failed", $time);

  // The attempts of the ticks at 5 and 15 are pending at the end, with no more events
  initial begin
    repeat (2) begin
      #5 clk = 1;
      #5 clk = 0;
    end
  end
  final $write("*-* All Finished *-*\n");
endmodule
