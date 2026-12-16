// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`define stop $stop
`define checkh(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv,
               expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);

// Interface variables written by a blocking assignment in an always procedure, and by a
// nonblocking assignment through a virtual interface, in the same or in another instance, in
// IEEE 1800-2023 order (4.9.3, 4.9.4, 10.4.2). The scenarios are compiled separately, as each
// changes where the writers run.
interface ifc;
  logic v;
endinterface

class Drv;
  virtual ifc vif;
  task put(logic x);
    vif.v <= x;
  endtask
endclass

module t;
  localparam realtime STEP = 1ns;
  logic a = 0;
  int checks = 0;

`ifdef T_CLOCKED
  // Nonblocking via a handle from clocked logic
  logic clk = 0;
  logic clk_val = 0;
  ifc shared_i ();
  Drv shared_d;

  always @(a) shared_i.v = a;
  always @(posedge clk) shared_d.put(clk_val);

  task automatic check(logic s, string what);
    `checkh(shared_i.v, s);
    ++checks;
  endtask

  initial begin
    shared_d = new;
    shared_d.vif = shared_i;
    #STEP;
    a = 1;
    #STEP;
    check(1, "blocking");
    clk_val = 0;
    clk = 1;
    #STEP;
    check(0, "nonblocking after blocking");
    clk = 0;
    a = 1;  // No change, so no event, so no blocking write
    #STEP;
    check(0, "no blocking write without an event");
    clk_val = 1;
    a = 0;  // Blocking write in the active region
    clk = 1;  // Nonblocking update later in the same time step
    #STEP;
    check(1, "nonblocking after blocking in one time step");
    clk = 0;
    a = 1;
    #STEP;
    check(1, "blocking after nonblocking");
    `checkd(checks, 5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
`elsif T_WAKE
  // Processes woken around the nonblocking update
  ifc shared_i ();
  Drv shared_d;

  always @(a) shared_i.v = a;

  task automatic check(logic s, string what);
    `checkh(shared_i.v, s);
    ++checks;
  endtask

  initial begin
    shared_d = new;
    shared_d.vif = shared_i;
    #STEP;
    a = 1;
    #STEP;
    check(1, "blocking");
    shared_d.put(1);
    #0;
    a = 0;  // Blocking write from the inactive region, before the NBA region
    #STEP;
    check(1, "nonblocking after blocking woken from the inactive region");
    shared_d.put(0);
    @(shared_i.v);  // Woken by the nonblocking update
    a = 1;  // Blocking write after it
    #STEP;
    check(1, "blocking after nonblocking in one time step");
    `checkd(checks, 3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
`elsif T_TASK
  // A class task, forked by a method of an object, updating through a virtual interface what
  // an always procedure also writes
  class Agent;
    virtual ifc vif;
    task run();
      fork
        drive();
      join_none
    endtask
    task drive();
      vif.v <= 1'b0;
      #(2 * STEP);
      vif.v <= 1'b1;
      #(2 * STEP);
      vif.v <= 1'b0;
    endtask
  endclass

  logic rst_n;
  ifc rst_i ();
  Agent agent;

  always @(rst_n) rst_i.v = rst_n;

  task automatic check(logic s, string what);
    `checkh(rst_i.v, s);
    ++checks;
  endtask

  initial begin
    agent = new;
    agent.vif = rst_i;
    rst_n = 1;
    #(STEP / 2);
    check(1, "blocking");
    #(STEP / 2);
    agent.run();  // Nonblocking updates at 1, 3 and 5 steps
    #(STEP / 2);
    check(0, "nonblocking");
    #(STEP / 2);
    rst_n = 1;  // No change, so no event, so no blocking write
    #(STEP / 2);
    check(0, "no blocking write without an event");
    #(STEP / 2);
    rst_n = 0;  // Blocking write, then the nonblocking update in the same time step
    #(STEP / 2);
    check(1, "nonblocking after blocking in one time step");
    #(STEP / 2);
    #STEP;
    #(STEP / 2);
    check(0, "nonblocking again");
    #(STEP / 2);
    rst_n = 1;
    #(STEP / 2);
    check(1, "blocking after nonblocking");
    `checkd(checks, 6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
`elsif T_SPLIT
  // Distinct instances: blocking writes to one, nonblocking via a handle to the other
  ifc blk_i ();
  ifc nba_i ();
  Drv nba_d;

  always @(a) blk_i.v = a;

  task automatic check(logic b, logic n, string what);
    `checkh(blk_i.v, b);
    `checkh(nba_i.v, n);
    ++checks;
  endtask

  initial begin
    nba_d = new;
    nba_d.vif = nba_i;
    #STEP;
    a = 1;
    nba_d.put(0);
    #STEP;
    check(1, 0, "both");
    a = 0;
    #STEP;
    check(0, 0, "blocking only");
    nba_d.put(1);
    #STEP;
    check(0, 1, "nonblocking only");
    a = 1;
    nba_d.put(0);
    #STEP;
    check(1, 0, "both in one time step");
    `checkd(checks, 4);
    $write("*-* All Finished *-*\n");
    $finish;
  end
`else
  // Same instance, nonblocking via a handle from unordered code
  ifc shared_i ();
  Drv shared_d;

  always @(a) shared_i.v = a;

  task automatic check(logic s, string what);
    `checkh(shared_i.v, s);
    ++checks;
  endtask

  initial begin
    shared_d = new;
    shared_d.vif = shared_i;
    #STEP;
    a = 1;
    #STEP;
    check(1, "blocking");
    shared_d.put(0);
    #STEP;
    check(0, "nonblocking after blocking");
    a = 1;  // No change, so no event, so no blocking write
    #STEP;
    check(0, "no blocking write without an event");
    a = 0;  // Blocking write in the active region
    shared_d.put(1);  // Nonblocking update later in the same time step
    #STEP;
    check(1, "nonblocking after blocking in one time step");
    fork
      begin
        #(STEP / 2);
        shared_d.put(0);
      end
    join_none
    #STEP;
    check(0, "nonblocking from a forked process");
    a = 1;
    #STEP;
    check(1, "blocking after nonblocking");
    `checkd(checks, 6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
`endif
endmodule
