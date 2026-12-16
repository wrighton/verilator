// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
`define checkd(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// Variables written by a blocking assignment in an always procedure under its own event control,
// and by nonblocking assignments from other processes: each case checks the values IEEE
// 1800-2023 4.9.3 and 4.9.4 give. The cases are in modules of their own, with types of their own,
// so they do not change how the others are scheduled.

// ---- comb_part
// A variable written by combinational logic in a part no nonblocking assignment updates, and
// by a blocking assignment in an always procedure in the part a nonblocking assignment from
// another process updates: the procedure is still kept from being combinational, and the
// nonblocking update in the same time step comes last (IEEE 1800-2023 4.9.3, 4.9.4). Also when
// the combinational logic writes its part of a member of an interface through a virtual
// interface, which may select any instance, and when the always procedure itself writes
// overlapping parts.
interface ifc_comb_part;
  logic [1:0] x;
endinterface

module comb_part;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic c = 0;
  logic d = 0;
  logic [1:0] v;
  logic [1:0] u;
  ifc_comb_part i0 ();
  ifc_comb_part i1 ();
  virtual ifc_comb_part vh = i1;
  int checks = 0;

  always @* v[0] = c;
  always @(a) v[1] = a;
  always @(posedge clk) v[1] <= d;
  always @* vh.x[0] = c;
  always @(a) i0.x[1] = a;
  always @(posedge clk) i0.x[1] <= d;
  always @(a) begin
    u = 2'b00;
    u[1] = a;
  end
  always @(posedge clk) u[1] <= d;

  task automatic check(logic [1:0] exp, string what);
    `checkh(v, exp);
    `checkh(u, {exp[1], 1'b0});
    `checkh(i0.x[1], exp[1]);
    `checkh(i1.x[0], exp[0]);
    ++checks;
  endtask

  initial begin
    #STEP;
    a = 1;
    c = 1;
    #STEP;
    check(2'b11, "blocking");
    a = 0;  // Blocking write in the active region
    d = 1;
    clk = 1;  // Nonblocking update later in the same time step
    #STEP;
    check(2'b11, "nonblocking after blocking in one time step");
    clk = 0;
    c = 0;
    #STEP;
    check(2'b10, "combinational");
    `checkd(checks, 3);
    done = 1;
  end
endmodule

// ---- mixed
// A variable written by a blocking assignment in an always procedure, and by a nonblocking
// assignment in another, updated in IEEE 1800-2023 order: the blocking write when its event
// control triggers (4.9.3, 9.4.2), the nonblocking update later, in the NBA region (4.9.4).
module mixed;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic d = 0;
  logic b_list;  // Blocking write
  logic [1:0] b_bits;  // Blocking write of both bits, nonblocking of one
  logic [7:0] tmp = 0;  // Blocking write, then read, in a procedure not sensitive to it
  logic [7:0] y = 0;
  logic [7:0] ff_x = 0;  // Blocking write of the low half, 'always_ff' update of the high half
  logic ff_q = 0;  // Blocking write in the same procedure, the exact overlap keeping it
  int checks = 0;

  // The nonblocking assignment first in source order for one of them
  always @(posedge clk) b_bits[1] <= d;
  always @(a) b_list = a;
  always @(a) b_bits = {a, a};
  always @(a) begin
    tmp = {7'd0, a} + 8'd1;
    y = tmp;
  end
  always @(posedge clk) b_list <= d;
  always @(posedge clk) tmp <= 8'h80;
  // Parts exactly disjoint from what the 'always_ff' writes: their longest static prefixes do
  // not overlap, which IEEE 1800-2023 9.2.2.2 and 9.2.2.4 allow
  always @(a) begin
    ff_x[3:0] = {4{a}};
    ff_q = a;
  end
  always_ff @(posedge clk) ff_x[7:4] <= {4{d}};
  always @(posedge clk) ff_q <= d;

  task automatic check(logic list, logic [1:0] bits, logic [7:0] t, logic [7:0] u, logic [7:0] x,
                       logic q, string what);
    `checkh(b_list, list);
    `checkh(b_bits, bits);
    `checkh(tmp, t);
    `checkh(y, u);
    `checkh(ff_x, x);
    `checkh(ff_q, q);
    ++checks;
  endtask

  initial begin
    #STEP;
    a = 1;  // Blocking writes
    #STEP;
    check(1, 2'b11, 8'h02, 8'h02, 8'h0f, 1, "blocking");
    d = 0;
    clk = 1;  // Nonblocking updates, not running the procedures again
    #STEP;
    check(0, 2'b01, 8'h80, 8'h02, 8'h0f, 0, "nonblocking after blocking");
    clk = 0;
    a = 1;  // No change, so no event, so no blocking write
    #STEP;
    check(0, 2'b01, 8'h80, 8'h02, 8'h0f, 0, "no blocking write without an event");
    d = 1;
    a = 0;  // Blocking writes in the active region
    clk = 1;  // Nonblocking updates later in the same time step
    #STEP;
    check(1, 2'b10, 8'h80, 8'h01, 8'hf0, 1, "nonblocking after blocking in one time step");
    clk = 0;
    a = 1;
    #STEP;
    check(1, 2'b11, 8'h02, 8'h02, 8'hff, 1, "blocking after nonblocking");
    a = 0;
    #STEP;
    check(0, 2'b00, 8'h01, 8'h01, 8'hf0, 0, "blocking again");
    `checkd(checks, 6);
    done = 1;
  end
endmodule

// ---- whole
// A variable written whole by a blocking assignment in an always procedure, and in part at a
// run-time index by a nonblocking assignment, or the other way round, in IEEE 1800-2023 order
// (4.9.3, 4.9.4)
module whole;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [6:0] i = 0;
  int j = 0;
  logic c = 0;
  logic [6:0] x;  // Written whole by the blocking assignment
  int k2 = 0;
  logic b = 0;
  logic [6:0] v = 0;
  logic [6:0] y = 0;  // Written whole by the nonblocking assignment
  int checks = 0;

  always @(i) x = i;
  always @(posedge clk) x[j] <= c;
  always @(k2 or b) y[k2] = b;
  always @(posedge clk) y <= v;

  initial begin
    for (int k = 0; k < 7; ++k) begin
      logic [6:0] e;
      j = k;
      c = ~k[0];
      v = 7'(k * 9 + 1);
      #STEP;
      i = 7'(k * 3 + 2);
      k2 = k;
      b = 1;
      #STEP;
      `checkh(x, 7'(k * 3 + 2));
      `checkh(y[k], 1'b1);
      clk = 1;  // Nonblocking updates, after the blocking writes in the same time step
      i = 7'(k * 5 + 64);
      b = 0;
      #STEP;
      e = 7'(k * 5 + 64);
      e[k] = ~k[0];
      `checkh(x, e);
      `checkh(y, 7'(k * 9 + 1));
      clk = 0;
      checks += 4;
    end
    `checkd(checks, 28);
    done = 1;
  end
endmodule

// ---- glitch
// A variable written by a blocking assignment in an always procedure, and by a nonblocking
// assignment in another, behaves on a zero-time change of the event expression as an always
// procedure under the same event control with no nonblocking assignment, which is not
// combinational either. (Verilator does not run such a procedure on a glitch that leaves the
// value unchanged, so the values are compared, not set.)
module glitch;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 1;
  logic b = 1;
  logic q = 0;
  logic v;  // Blocking write, and nonblocking from clocked logic
  logic w;  // Blocking write only, with 'q' read making the procedure not combinational
  int checks = 0;

  always @(b) v = ~b;
  always @(posedge clk) v <= a;
  always @(b) w = ~b ^ q;
  always @(posedge clk) q <= 1'b0;

  task automatic check(logic exp, string what);
    `checkh(v, exp);
    `checkh(w, exp);
    ++checks;
  endtask

  initial begin
    #STEP;
    b = 0;
    #STEP;
    check(1, "blocking");
    b = 1;
    #STEP;
    check(0, "blocking again");
    clk = 1;  // Nonblocking update of 'v'
    w = 1;  // And the same value for 'w'
    #STEP;
    check(1, "nonblocking");
    b = 0;
    b = 1;  // Zero-time change
    #STEP;
    `checkh(v, w);
    ++checks;
    b = 0;
    #STEP;
    check(1, "blocking after the zero-time change");
    `checkd(checks, 5);
    done = 1;
  end
endmodule

// ---- order
// Variables a bit of which is written by a blocking assignment in an always procedure under its
// own event control, and which nonblocking assignments from another process update in the same
// time step: whole, and bits below and above it, in every order. The nonblocking updates come
// last, in the NBA region (IEEE 1800-2023 4.9.3, 4.9.4), whatever the order of the nonblocking
// assignments. Also a blocking write in clocked logic of what an always_ff updates by a
// nonblocking assignment (order_multi_order).
module order;
  bit done = 0;  // Set when this case has passed
  order_bits_order u_bits ();
  order_multi_order u_multi ();

  initial begin
    wait (u_bits.done && u_multi.done);
    done = 1;
  end
endmodule

module order_bits_order;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic a = 0;
  logic [7:0] w0 = 0;
  logic [7:0] w1 = 0;
  logic [7:0] w2 = 0;
  logic [7:0] w3 = 0;
  logic [7:0] w4 = 0;
  logic [7:0] w5 = 0;
  logic [7:0] w6 = 0;
  logic [7:0] w7 = 0;

  always @(a) w0[5] = a;
  always @(a) w1[5] = a;
  always @(a) w2[5] = a;
  always @(a) w3[5] = a;
  always @(a) w4[5] = a;
  always @(a) w5[5] = a;
  always @(a) w6[5] = a;
  always @(a) w7[5] = a;

  initial begin
    #STEP;
    a = 1;
    clk = 1;  // Blocking writes in the active region
    // Nonblocking updates later in the same time step
    w0 <= 8'h00;
    w0[2] <= 1'b1;
    w1[2] <= 1'b1;
    w1 <= 8'h00;
    w2[2] <= 1'b1;
    w2[6] <= 1'b1;
    w2 <= 8'h00;
    w3[2] <= 1'b1;
    w3 <= 8'h00;
    w3[6] <= 1'b1;
    w4[6] <= 1'b1;
    w4[2] <= 1'b1;
    w4 <= 8'h00;
    w5[6] <= 1'b1;
    w5 <= 8'h00;
    w5[2] <= 1'b1;
    w6 <= 8'h00;
    w6[2] <= 1'b1;
    w6[6] <= 1'b1;
    w7 <= 8'h00;
    w7[6] <= 1'b1;
    w7[2] <= 1'b1;
    #STEP;
    `checkh(w0, 8'b00000100);
    `checkh(w1, 8'b00000000);
    `checkh(w2, 8'b00000000);
    `checkh(w3, 8'b01000000);
    `checkh(w4, 8'b00000000);
    `checkh(w5, 8'b00000100);
    `checkh(w6, 8'b01000100);
    `checkh(w7, 8'b01000100);
    done = 1;
  end
endmodule

module order_multi_order;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [7:0] a = 8'h11;
  logic [7:0] d = 8'h22;
  logic [7:0] w;  // Blocking clocked write of what an always_ff updates by NBA

  always @(posedge clk) w = a;
  always_ff @(posedge clk) w <= d;

  initial begin
    #STEP;
    a = 8'h4b;
    #STEP;
    clk = 1;
    #STEP;
    `checkh(w, 8'h22);
    clk = 0;
    #STEP;
    a = 8'h01;
    d = 8'h99;
    #STEP;
    clk = 1;
    #STEP;
    `checkh(w, 8'h99);
    done = 1;
  end
endmodule

// ---- vif
// Interface variables written by a blocking assignment in an always procedure, and by a
// nonblocking assignment through a virtual interface, in the same or in another instance, in
// IEEE 1800-2023 order (4.9.3, 4.9.4, 10.4.2). Each scenario has an interface and class of its
// own, as each changes where the writers run.
interface ifc_vif;
  logic v;
endinterface

class Drv_vif;
  virtual ifc_vif vif;
  task put(logic x);
    vif.v <= x;
  endtask
endclass

module vif;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic a = 0;
  int checks = 0;

  // Same instance, nonblocking via a handle from unordered code
  ifc_vif shared_i ();
  Drv_vif shared_d;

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
    done = 1;
  end
endmodule

// ---- vif_clk
// Interface variables written by a blocking assignment in an always procedure, and by a
// nonblocking assignment through a virtual interface, in the same or in another instance, in
// IEEE 1800-2023 order (4.9.3, 4.9.4, 10.4.2). Each scenario has an interface and class of its
// own, as each changes where the writers run.
interface ifc_vif_clk;
  logic v;
endinterface

class Drv_vif_clk;
  virtual ifc_vif_clk vif;
  task put(logic x);
    vif.v <= x;
  endtask
endclass

module vif_clk;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic a = 0;
  int checks = 0;

  // Nonblocking via a handle from clocked logic
  logic clk = 0;
  logic clk_val = 0;
  ifc_vif_clk shared_i ();
  Drv_vif_clk shared_d;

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
    done = 1;
  end
endmodule

// ---- vif_wake
// Interface variables written by a blocking assignment in an always procedure, and by a
// nonblocking assignment through a virtual interface, in the same or in another instance, in
// IEEE 1800-2023 order (4.9.3, 4.9.4, 10.4.2). Each scenario has an interface and class of its
// own, as each changes where the writers run.
interface ifc_vif_wake;
  logic v;
endinterface

class Drv_vif_wake;
  virtual ifc_vif_wake vif;
  task put(logic x);
    vif.v <= x;
  endtask
endclass

module vif_wake;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic a = 0;
  int checks = 0;

  // Processes woken around the nonblocking update
  ifc_vif_wake shared_i ();
  Drv_vif_wake shared_d;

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
    done = 1;
  end
endmodule

// ---- vif_task
// Interface variables written by a blocking assignment in an always procedure, and by a
// nonblocking assignment through a virtual interface, in the same or in another instance, in
// IEEE 1800-2023 order (4.9.3, 4.9.4, 10.4.2). Each scenario has an interface and class of its
// own, as each changes where the writers run.
interface ifc_vif_task;
  logic v;
endinterface

class Drv_vif_task;
  virtual ifc_vif_task vif;
  task put(logic x);
    vif.v <= x;
  endtask
endclass

module vif_task;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic a = 0;
  int checks = 0;

  // A class task, forked by a method of an object, updating through a virtual interface what
  // an always procedure also writes
  class Agent;
    virtual ifc_vif_task vif;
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
  ifc_vif_task rst_i ();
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
    done = 1;
  end
endmodule

// ---- vif_split
// Interface variables written by a blocking assignment in an always procedure, and by a
// nonblocking assignment through a virtual interface, in the same or in another instance, in
// IEEE 1800-2023 order (4.9.3, 4.9.4, 10.4.2). Each scenario has an interface and class of its
// own, as each changes where the writers run.
interface ifc_vif_split;
  logic v;
endinterface

class Drv_vif_split;
  virtual ifc_vif_split vif;
  task put(logic x);
    vif.v <= x;
  endtask
endclass

module vif_split;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic a = 0;
  int checks = 0;

  // Distinct instances: blocking writes to one, nonblocking via a handle to the other
  ifc_vif_split blk_i ();
  ifc_vif_split nba_i ();
  Drv_vif_split nba_d;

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
    done = 1;
  end
endmodule

// ---- vif_arr
// An interface variable written by a blocking assignment in an always procedure, and by a
// nonblocking assignment through an element of a virtual interface array selected at a constant
// index, in IEEE 1800-2023 order (4.9.3, 4.9.4)
interface ifc_vif_arr;
  logic v;
endinterface

module vif_arr;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic a = 0;
  ifc_vif_arr ifcs[2] ();
  virtual ifc_vif_arr vifs[2];
  int checks = 0;

  always @(a) ifcs[1].v = a;

  task automatic check(logic s, string what);
    `checkh(ifcs[1].v, s);
    ++checks;
  endtask

  initial begin
    vifs[0] = ifcs[0];
    vifs[1] = ifcs[1];
    #STEP;
    a = 1;
    #STEP;
    check(1, "blocking");
    vifs[1].v <= 0;
    #STEP;
    check(0, "nonblocking after blocking");
    a = 1;  // No change, so no event, so no blocking write
    #STEP;
    check(0, "no blocking write without an event");
    a = 0;  // Blocking write in the active region
    vifs[1].v <= 1;  // Nonblocking update later in the same time step
    #STEP;
    check(1, "nonblocking after blocking in one time step");
    `checkd(checks, 4);
    done = 1;
  end
endmodule

// ---- vif_nested
// A member of an interface written by a blocking assignment in an always procedure, and by a
// nonblocking assignment from another process through a virtual interface reached through a
// handle: one held in another interface, and one held in a class object, written outside its
// methods. Each procedure is kept from being combinational, so it runs only when its event
// control triggers, and its write is ordered before the nonblocking update of the same time
// step, which comes last (IEEE 1800-2023 4.9.3, 4.9.4).

interface nest_ifc_vif_nested;
  logic [7:0] x = 0;
endinterface

interface nest_holder_vif_nested;
  virtual nest_ifc_vif_nested vh;
endinterface

interface nest_obj_ifc_vif_nested;
  logic [7:0] x = 0;
endinterface

class NestHolder_vif_nested;
  virtual nest_obj_ifc_vif_nested vh;
endclass

module vif_nested;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [7:0] d = 8'h11;
  logic [7:0] e = 8'h00;
  int checks = 0;

  // Through a virtual interface held in another interface
  nest_ifc_vif_nested vi ();
  nest_holder_vif_nested holder ();
  virtual nest_holder_vif_nested vholder;
  always @(e) vi.x = e;
  always @(posedge clk) vholder.vh.x <= d;

  // Through a virtual interface held in a class object
  nest_obj_ifc_vif_nested ci ();
  NestHolder_vif_nested obj;
  always @(e) ci.x = e ^ 8'hff;
  always @(posedge clk) obj.vh.x <= d ^ 8'hff;

  task automatic check(logic [7:0] exp);
    `checkh(vi.x, exp);
    `checkh(ci.x, exp ^ 8'hff);
    ++checks;
  endtask

  initial begin
    vholder = holder;
    holder.vh = vi;
    obj = new;
    obj.vh = ci;
    #STEP;
    e = 8'h22;  // Blocking writes only
    #STEP;
    check(8'h22);
    e = 8'h33;  // Blocking writes, then the nonblocking updates in the same time step
    clk = 1;
    #STEP;
    check(8'h11);
    clk = 0;
    d = 8'h44;
    #STEP;
    check(8'h11);  // No event: no write
    e = 8'h55;
    #STEP;
    check(8'h55);
    clk = 1;  // Nonblocking updates only
    #STEP;
    check(8'h44);
    `checkd(checks, 5);
    done = 1;
  end
endmodule

// ---- iface_cowriter
// A member of one instance of an interface written by a procedure kept from being combinational
// and updated by a nonblocking assignment, and the same member of another instance written by
// always_comb: as no handle reaches either, the write of the other instance does not stop the
// procedure from being kept
interface ifc_iface_cowriter;
  logic [7:0] x;
endinterface

module iface_cowriter;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic [7:0] a = 0;
  logic [7:0] b = 0;
  logic [7:0] d = 0;
  ifc_iface_cowriter i0 ();
  ifc_iface_cowriter i1 ();

  always @(a) i0.x = a;
  always_comb i1.x = b;
  always @(posedge clk) i0.x <= d;

  initial begin
    #STEP;
    a = 8'h11;
    #STEP;
    `checkh(i0.x, 8'h11);
    b = 8'h22;
    #STEP;
    `checkh(i1.x, 8'h22);
    d = 8'h33;
    a = 8'h44;
    clk = 1;
    #STEP;
    `checkh(i0.x, 8'h33);
    `checkh(i1.x, 8'h22);
    done = 1;
  end
endmodule

// ---- clk_disjoint
// A procedure kept from being combinational, with a blocking write in clocked logic of a part
// exactly disjoint from what it writes, through a function: as their longest static prefixes do
// not overlap, the procedure is still kept, and the values are as IEEE 1800-2023 4.9.3, 4.9.4
// order them
module clk_disjoint;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic clk2 = 0;
  logic [7:0] c = 0;
  logic [7:0] d = 0;
  logic [7:0] x = 0;
  logic [3:0] a = 0;

  always @(a) x[7:4] = a;
  function automatic logic [3:0] low(logic [7:0] v);
    return v[3:0];
  endfunction

  always @(posedge clk2) x[3:0] = low(c);
  always @(posedge clk) x[7:4] <= d[7:4];

  initial begin
    #STEP;
    a = 4'h1;
    #STEP;
    `checkh(x, 8'h10);
    c = 8'h0a;
    clk2 = 1;
    #STEP;
    `checkh(x, 8'h1a);
    d = 8'h50;
    a = 4'h2;
    clk = 1;
    #STEP;
    `checkh(x, 8'h5a);
    clk = 0;
    clk2 = 0;
    #STEP;
    a = 4'h3;
    c = 8'h0b;
    clk2 = 1;
    #STEP;
    `checkh(x, 8'h3b);
    done = 1;
  end
endmodule

// ---- init_disjoint
// Procedures kept from being combinational, with a blocking write of an exactly disjoint part in
// an initial procedure, with an event control or without one: the procedures are still kept, and
// the values are as IEEE 1800-2023 4.9.3, 4.9.4 order them
module init_disjoint;
  bit done = 0;  // Set when this case has passed
  localparam realtime STEP = 1ns;
  logic clk = 0;
  logic clk2 = 0;
  logic [3:0] a = 0;
  logic [7:0] c = 0;
  logic [7:0] d = 0;
  logic [7:0] x;
  logic [7:0] y;

  always @(a) x[7:4] = a;
  initial begin
    @(posedge clk2) x[3:0] = c[3:0];
  end
  always @(posedge clk) x[7:4] <= d[7:4];
  always @(a) y[7:4] = a;
  initial y[3:0] = 4'h5;
  always @(posedge clk) y[7:4] <= d[7:4];

  initial begin
    #STEP;
    a = 4'h1;
    #STEP;
    `checkh(x[7:4], 4'h1);
    `checkh(y, 8'h15);
    c = 8'h2a;
    clk2 = 1;
    #STEP;
    `checkh(x, 8'h1a);
    d = 8'h50;
    clk = 1;
    #STEP;
    `checkh(x, 8'h5a);
    `checkh(y, 8'h55);
    clk = 0;
    #STEP;
    a = 4'h3;
    #STEP;
    `checkh(x, 8'h3a);
    `checkh(y, 8'h35);
    done = 1;
  end
endmodule

// ---- sens_queue_deadvar
// A procedure sensitive to a queue, whose changes clocked logic cannot detect, writing a variable
// a nonblocking assignment also writes but nothing reads: it is not kept from being
// combinational, and builds as before
module sens_queue_deadvar;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic [7:0] d = 0;
  logic [7:0] x;  // Never read
  logic [7:0] y;
  int q[$];
  always @(q) begin
    x = 8'(q.size());
    y = 8'(q.size());
  end
  always @(posedge clk) x <= d;
  initial begin
    #10 d = 8'h5a;
    q.push_back(1);
    q.push_back(2);
    q.push_back(3);
    #1 `checkh(y, 8'h03);
    #9 clk = 1;
    #1 `checkh(y, 8'h03);
    #9 clk = 0;
    #10 q.pop_back();
    #1 `checkh(y, 8'h02);
    done = 1;
  end
endmodule

// ---- rtr_mirror
// A test bench mirroring a reset into one instance of an interface by an always procedure,
// another instance of which is continuously assigned, while a driver class updates the member
// through a virtual interface from tasks a process started by an initial procedure runs. The
// handle cannot legally select the continuously assigned instance (IEEE 1800-2023 6.5), so the
// procedure is kept from being combinational, and the nonblocking updates come last
interface rst_if_rtr_mirror;
  logic rst_n;
endinterface

class RstDrv_rtr_mirror;
  virtual rst_if_rtr_mirror vif;
  task reset_phase();
    vif.rst_n <= 1;
    #5 vif.rst_n <= 0;
    #5 vif.rst_n <= 1;
  endtask
  task run_phase();
    #20 vif.rst_n <= 0;
    #5 vif.rst_n <= 1;
  endtask
endclass

module rtr_mirror;
  bit done = 0;  // Set when this case has passed
  logic rst_n = 0;
  logic unoc_rst_n = 0;
  rst_if_rtr_mirror i ();
  rst_if_rtr_mirror j ();
  RstDrv_rtr_mirror drv;

  always @(rst_n) i.rst_n = rst_n;
  assign j.rst_n = unoc_rst_n;

  initial begin
    drv = new;
    drv.vif = i;
    fork
      begin
        drv.reset_phase();
        drv.run_phase();
      end
    join_none
    #1 `checkh(i.rst_n, 1'b1);
    `checkh(j.rst_n, 1'b0);
    #1 rst_n = 1;
    #1 `checkh(i.rst_n, 1'b1);
    #3 `checkh(i.rst_n, 1'b0);
    unoc_rst_n = 1;
    #1 `checkh(j.rst_n, 1'b1);
    rst_n = 0;
    #1 `checkh(i.rst_n, 1'b0);
    rst_n = 1;
    #1 `checkh(i.rst_n, 1'b1);
    #2 `checkh(i.rst_n, 1'b1);
    // The nonblocking update of the same time step comes last
    #19 rst_n = 0;
    #1 `checkh(i.rst_n, 1'b0);
    #5 `checkh(i.rst_n, 1'b1);
    done = 1;
  end
endmodule

// ---- vif_others
// A member of an interface written by an always procedure in one instance and updated through
// a virtual interface, and in other instances by always_comb, always_latch, a continuous
// assignment, always_ff and an always with no event control: a handle cannot legally select
// those instances (IEEE 1800-2023 6.5, 9.2.2.2, 9.2.2.4), so the procedure is kept from being
// combinational
interface ifc_vif_others (
    input logic clk
);
  logic [7:0] q;
endinterface

class Drv_vif_others;
  virtual ifc_vif_others vif;
  task put(logic [7:0] v);
    vif.q <= v;
  endtask
endclass

module vif_others;
  bit done = 0;  // Set when this case has passed
  logic clk = 0;
  logic [7:0] a = 0;
  logic [7:0] b = 0;
  ifc_vif_others i0 (.clk(clk));
  ifc_vif_others i1 (.clk(clk));
  ifc_vif_others i2 (.clk(clk));
  ifc_vif_others i3 (.clk(clk));
  ifc_vif_others i4 (.clk(clk));
  ifc_vif_others i5 (.clk(clk));
  Drv_vif_others drv;

  always @(a) i0.q = a;
  always_comb i1.q = b;
  always_latch if (b[0]) i2.q = b;
  assign i3.q = b;
  always_ff @(posedge clk) i4.q <= b;
  always begin
    #4;
    i5.q = b;
  end

  initial begin
    drv = new;
    drv.vif = i0;
    #1 a = 8'h11;
    b = 8'h23;
    #1 `checkh(i0.q, 8'h11);
    `checkh(i1.q, 8'h23);
    `checkh(i2.q, 8'h23);
    `checkh(i3.q, 8'h23);
    clk = 1;
    #1 `checkh(i4.q, 8'h23);
    drv.put(8'h77);
    a = 8'h22;
    #1 `checkh(i0.q, 8'h77);
    `checkh(i5.q, 8'h23);
    a = 8'h33;
    #1 `checkh(i0.q, 8'h33);
    done = 1;
  end
endmodule

module t;
  comb_part u_comb_part ();
  mixed u_mixed ();
  whole u_whole ();
  glitch u_glitch ();
  order u_order ();
  vif u_vif ();
  vif_clk u_vif_clk ();
  vif_wake u_vif_wake ();
  vif_task u_vif_task ();
  vif_split u_vif_split ();
  vif_arr u_vif_arr ();
  vif_nested u_vif_nested ();
  iface_cowriter u_iface_cowriter ();
  clk_disjoint u_clk_disjoint ();
  init_disjoint u_init_disjoint ();
  sens_queue_deadvar u_sens_queue_deadvar ();
  rtr_mirror u_rtr_mirror ();
  vif_others u_vif_others ();

  initial begin
    wait (u_comb_part.done && u_mixed.done && u_whole.done && u_glitch.done && u_order.done && u_vif.done && u_vif_clk.done && u_vif_wake.done && u_vif_task.done && u_vif_split.done && u_vif_arr.done && u_vif_nested.done && u_iface_cowriter.done && u_clk_disjoint.done && u_init_disjoint.done && u_sens_queue_deadvar.done && u_rtr_mirror.done && u_vif_others.done);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
