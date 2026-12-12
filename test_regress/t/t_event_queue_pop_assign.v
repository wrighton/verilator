// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An event popped from a queue and assigned to another event variable refers to the same
// synchronization object (IEEE 1800-2023 7.10.2.4, 7.10.2.5, 15.5.5.1)
class Cls;
  event x, y, z, w, v, u;
  event q[$];
  event qa[2][$];
  static event sq[$];
  function void take();
    y = q.pop_back();
  endfunction
endclass

module t;
  Cls c;
  int hits[string];

  task automatic local_pop(output event o);
    event lq[$];
    lq.push_back(c.x);
    o = lq.pop_front();
  endtask

  initial begin
    c = new;
    // From a queue member, by pop_front
    c.q.push_back(c.x);
    c.w = c.q.pop_front();
    `checkd(c.q.size(), 0);
    // By pop_back, in a method of the class
    c.q.push_back(c.x);
    c.q.push_back(c.z);
    c.take();
    `checkd(c.q.size(), 1);
    // From a queue in an array member
    c.qa[1].push_back(c.z);
    c.v = c.qa[1].pop_front();
    `checkd(c.qa[1].size(), 0);
    // From a static queue of the class
    Cls::sq.push_back(c.x);
    c.u = Cls::sq.pop_front();
    `checkd(Cls::sq.size(), 0);
    fork
      begin
        @(c.w);
        hits["w"]++;
      end
      begin
        @(c.y);
        hits["y"]++;
      end
      begin
        @(c.v);
        hits["v"]++;
      end
      begin
        @(c.u);
        hits["u"]++;
      end
    join_none
    #1;
    ->c.x;
    #1;
    `checkd(hits["w"], 1);
    `checkd(hits["y"], 0);
    `checkd(hits["v"], 0);
    `checkd(hits["u"], 1);
    ->c.z;
    #1;
    `checkd(hits["y"], 1);
    `checkd(hits["v"], 1);
    // Triggering the copy triggers the event popped
    fork
      begin
        @(c.z);
        hits["z"]++;
      end
    join_none
    #1;
    ->c.v;
    #1;
    `checkd(hits["z"], 1);
    // From an automatic queue into an output argument
    c.w = c.z;
    local_pop(c.w);
    fork
      begin
        @(c.w);
        hits["w"]++;
      end
    join_none
    #1;
    ->c.x;
    #1;
    `checkd(hits["w"], 2);
    // By a nonblocking assignment
    c.v = c.x;
    c.qa[0].push_back(c.z);
    c.v <= c.qa[0].pop_front();
    `checkd(c.qa[0].size(), 0);
    `checkd(c.v == c.x, 1'b1);
    #1;
    `checkd(c.v == c.z, 1'b1);
    fork
      begin
        @(c.v);
        hits["v"]++;
      end
    join_none
    #1;
    ->c.z;
    #1;
    `checkd(hits["v"], 2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
