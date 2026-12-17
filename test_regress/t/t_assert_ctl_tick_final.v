// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// The fail action of an attempt pending at the end of simulation runs there: of a negated
// property, the default error replaces one calling a task with a timing control or a nonblocking
// assignment, which a final block cannot run; a nonblocking event trigger runs as a blocking one

module t;
  logic clk = 0;
  bit a = 1;
  bit b = 0;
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
    $display("[%0t] %s", $time, tag);
  endtask
  function automatic void show_f(string tag);
    $display("[%0t] %s", $time, tag);
  endfunction

  // The attempts of the two ticks are pending at the end, where each fails
  assert property (@(posedge clk) not (a |-> ##3 b))
  else set_q();
  assert property (@(posedge clk) not (a |-> ##3 b))
  else wait_q();
  assert property (@(posedge clk) not (a |-> ##3 b))
  else show("negated task");
  assert property (@(posedge clk) not (a |-> ##3 b))
  else show_f("negated function");
  assert property (@(posedge clk) not (a |-> ##3 b))
  else begin
    ->>e;
    show("negated event trigger");
  end
  // A strong consequent pending at the end fails there, running a task
  assert property (@(posedge clk) a ##1 a |-> s_eventually b)
  else show("strong task");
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
