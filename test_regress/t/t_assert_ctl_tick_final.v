// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The fail action of an attempt pending at the end of simulation runs there: of a negated
// property, the default error replaces one a final block cannot run, calling a task with a
// timing control or a nonblocking assignment, also a virtual method one of whose overrides has
// one, or with a statement of a process, as 'disable fork' or a 'fork' not joining all; a
// nonblocking event trigger runs as a blocking one. Each line counts in no order.

module t;
  logic clk = 0;
  bit a = 1;
  // Varying, but 0 until after the end of the simulation, unlike a constant
  bit b = 0;
  initial #1000 b = 1;
  int ct = 4;
  bit q = 0;
  event e;
  task automatic set_q;
    q <= 1;
  endtask
  task automatic wait_q;
    #1 q = 0;
  endtask
  task automatic show(string tag);
    $display("%s", tag);
  endtask
  function automatic void show_f(string tag);
    $display("%s", tag);
  endfunction
  class Base;
    virtual task run(string tag);
      $display("%s", tag);
    endtask
    virtual task run_wait(string tag);
      #1 $display("%s", tag);
    endtask
  endclass
  class Sub extends Base;
    virtual task run(string tag);
      #1 $display("%s", tag);
    endtask
    virtual task run_wait(string tag);
      $display("%s", tag);
    endtask
  endclass
  class Plain;
    virtual task run_plain(string tag);
      $display("%s", tag);
    endtask
  endclass
  Sub sub = new;
  Base base = sub;
  Plain plain = new;

  // The attempts of the two ticks are pending at the end, where each fails
  assert property (@(posedge clk) not (a |-> ##3 b))
  else set_q();
  assert property (@(posedge clk) not (a |-> ##3 b))
  else wait_q();
  assert property (@(posedge clk) not (a |-> ##3 b))
  else show("TASK");
  assert property (@(posedge clk) not (a |-> ##3 b))
  else show_f("FUNCTION");
  assert property (@(posedge clk) not (a |-> ##3 b))
  else begin
    ->>e;
    show("EVENT_TRIGGER");
  end
  assert property (@(posedge clk) not (a |-> ##3 b))
  else base.run("VIRTUAL_BAD");
  assert property (@(posedge clk) not (a |-> ##3 b))
  else base.run_wait("VIRTUAL_WAIT_BAD");
  assert property (@(posedge clk) not (a |-> ##3 b))
  else plain.run_plain("VIRTUAL_PLAIN");
  assert property (@(posedge clk) not (a |-> ##3 b))
  else begin
    disable fork;
    show("DISABLE_FORK_BAD");
  end
  assert property (@(posedge clk) not (a |-> ##3 b))
  else
    fork
      show("FORK_BAD");
    join_none
  // A strong consequent pending at the end fails there, running a task
  assert property (@(posedge clk) a ##1 a |-> s_eventually b)
  else show("STRONG_TASK");
  // Before the controls the last two call at the end
  assert property (@(posedge clk) not (a |-> ##3 b))
  else $assertcontrol(ct);
  assert property (@(posedge clk) not (a |-> ##3 b))
  else $assertkill;

  initial begin
    repeat (2) begin
      #1 clk = 1;
      #1 clk = 0;
    end
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
