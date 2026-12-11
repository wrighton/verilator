// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// A force of an input port to a net selected by a variable only randomization writes, in
// response to the connection of the port, remains separate
module force_rand_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.rnet;
    #2;
    release p;
  end
endmodule

// A force of an input port to a net selected by a static random variable of a class,
// randomized in response to the connection of the port, remains separate
class force_rand_sel;
  static rand bit [6:0] value;
endclass

module force_rand_static_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.s_rnet;
    #2;
    release p;
  end
endmodule

// A force of an input port to a net a clocking block drives, on a clock from a generator in an
// interface selected by values class code writes, collapses in a testbench whose classes use
// mailboxes, semaphores, processes and randomization
interface force_rand_clk_if (
    output wire clk
);
  logic clk_r;
  int high = 4, low = 6;
  bit en;
  logic park;
  // The delays are known only at run time, which ZERODLY reports
  // verilator lint_off ZERODLY
  always @(high, low) begin
    clk_r = 1'b0;
    forever begin
      #($urandom_range(high, high)) clk_r = 1'b1;
      #($urandom_range(low, low)) clk_r = 1'b0;
    end
  end
  // verilator lint_on ZERODLY
  function void configure(int h, int l, logic p);
    high = h;
    low = l;
    park = p;
  endfunction
  function void set_enable(bit e);
    en = e;
  endfunction
  assign clk = en ? clk_r : park;
endinterface

interface force_rand_bus_if (
    input logic clk
);
  wire [6:0] data;
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface force_rand_wrap_if (
    input logic clk,
    input wire [6:0] data
);
  force_rand_bus_if bus (.clk(clk));
  bit active = 1'b0;
  bit ready = 1'b0;
  class proxy;
    function new();
      ready = 1'b1;
    endfunction
    function void set_active();
      active = 1'b1;
    endfunction
  endclass
  proxy m_proxy = new;
  assign bus.data = (active && ready) ? 'z : data;
  initial begin
    wait (active === 1'b1);
    force data = bus.data;
  end
endinterface

module force_rand_dut (
    input clk,
    input [6:0] data,
    output logic [6:0] seen
);
  always_ff @(posedge clk) seen <= data;
endmodule

bind force_rand_dut force_rand_wrap_if h (.*);

class force_rand_item;
  rand bit [6:0] value;
  constraint c_value {value inside {[7'h50 : 7'h5f]};}
endclass

// UVM-like: components started by a package task run_test() called from an initial block, a
// clock driver reached through a handle of its base class
virtual class force_rand_component;
  pure virtual task run_phase();
endclass

class force_rand_clk_driver extends force_rand_component;
  virtual force_rand_clk_if vif;
  mailbox #(force_rand_item) items = new;
  semaphore lock = new(1);
  process proc;
  int seed;
  virtual task run_phase();
    force_rand_item item;
    proc = process::self();
    lock.get();
    vif.configure(5, 5, 1'b0);
    vif.set_enable(1'b1);
    lock.put();
    if (std::randomize(seed) with {seed > int'(vif.park);} == 0) $stop;
    item = new;
    if (item.randomize() == 0) $stop;
    items.put(item);
  endtask
endclass

package force_rand_pkg;
  force_rand_component components[$];
  task automatic run_test();
    foreach (components[i]) begin
      automatic force_rand_component c = components[i];
      fork
        c.run_phase();
      join_none
    end
  endtask
endpackage

// A static method of the same name as a method of the testbench, called from a process
class force_rand_other;
  static function int run_phase(int n);
    return n + 1;
  endfunction
endclass

// Clocks only pre_randomize and post_randomize write, randomized in response to the connection
// of a forced port
class force_rand_post;
  rand bit [3:0] a;
  function void post_randomize();
    t.p_clk = ~t.p_clk;
  endfunction
endclass

class force_rand_pre;
  rand bit [3:0] a;
  function void pre_randomize();
    t.q_clk = ~t.q_clk;
  endfunction
endclass

interface force_rand_post_src_if #(
    parameter int ID = 0
) (
    input logic clk
);
  wire [6:0] data;
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

module force_rand_post_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.p_src.data;
    #2;
    release p;
  end
endmodule

// Clocks written by the post_randomize of an object a random handle, or a random array, holds,
// and by a function a constraint calls, randomized in response to the connection of a forced
// port
class force_rand_sub_a;
  rand bit v;
  function void post_randomize();
    t.ha_clk = ~t.ha_clk;
  endfunction
endclass

class force_rand_holder_a;
  rand force_rand_sub_a s;
  function new();
    s = new;
  endfunction
endclass

class force_rand_sub_b;
  rand bit v;
  function void post_randomize();
    t.hb_clk = ~t.hb_clk;
  endfunction
endclass

class force_rand_holder_b;
  rand force_rand_sub_b s[1];
  function new();
    s[0] = new;
  endfunction
endclass

class force_rand_constrained;
  rand bit [3:0] r;
  function bit [3:0] pick();
    t.hc_clk = ~t.hc_clk;
    return 4'h1;
  endfunction
  constraint c_r {r == pick();}
endclass

module force_rand_hook0_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.ha_src.data;
    #2;
    release p;
  end
endmodule

module force_rand_hook1_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.hb_src.data;
    #2;
    release p;
  end
endmodule

module force_rand_hook2_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.hc_src.data;
    #2;
    release p;
  end
endmodule

module force_rand_pre_child (
    input wire [6:0] p
);
  initial begin
    #1;
    force p = t.q_src.data;
    #2;
    release p;
  end
endmodule

module t;
  // Randomized from the connection, remaining separate
  logic [6:0] raw = 7'h52;
  wire [6:0] net;
  logic [6:0] rhs = 7'h11;
  bit roff;
  wire [6:0] rnet;
  assign net = raw;
  assign rnet = roff ? 7'bz : rhs;
  initial begin
    forever begin
      @(net);
      if (std::randomize(rhs) with {rhs == (net ^ 7'h01);} == 0) $stop;
    end
  end
  force_rand_child c (.p(net));
  initial begin
    #0.5;
    raw = 7'h54;
    #1.5;
    `checkh(net, 7'h54);
    `checkh(c.p, 7'h55);
    #2;
    `checkh(c.p, 7'h54);
  end

  // Randomized as a static variable of a class from the connection, remaining separate
  logic [6:0] s_raw = 7'h52;
  wire [6:0] s_net, s_rnet;
  bit s_off;
  force_rand_sel s_obj;
  assign s_net = s_raw;
  assign s_rnet = s_off ? 7'bz : force_rand_sel::value;
  initial begin
    s_obj = new;
    forever begin
      @(s_net);
      if (s_obj.randomize() == 0) $stop;
    end
  end
  force_rand_static_child sc (.p(s_net));
  initial begin
    #0.5;
    s_raw = 7'h54;
    #1.5;
    `checkh(s_net, 7'h54);
    `checkh(sc.p, force_rand_sel::value);
  end

  // Forced to a net a clocking block drives on a clock post_randomize writes, remaining separate
  logic [6:0] p_raw = 7'h52;
  wire [6:0] p_net;
  logic p_clk = 1'b0;
  force_rand_post p_obj = new;
  assign p_net = p_raw;
  force_rand_post_src_if p_src (.clk(p_clk));
  assign p_src.data = 'z;
  always @(p_net) void'(p_obj.randomize());
  force_rand_post_child pc (.p(p_net));
  initial begin
    #2;
    `checkh(p_net, 7'h52);
  end

  // Forced to a net a clocking block drives on a clock pre_randomize writes, remaining separate
  logic [6:0] q_raw = 7'h52;
  wire [6:0] q_net;
  logic q_clk = 1'b0;
  force_rand_pre q_obj = new;
  assign q_net = q_raw;
  force_rand_post_src_if #(1) q_src (.clk(q_clk));
  assign q_src.data = 'z;
  always @(q_net) void'(q_obj.randomize());
  force_rand_pre_child qc (.p(q_net));
  initial begin
    #2;
    `checkh(q_net, 7'h52);
  end

  // Forced to nets clocking blocks drive on clocks written by hooks of nested random objects and
  // by a constraint function, remaining separate
  logic [6:0] h_raw = 7'h52;
  wire [6:0] ha_net, hb_net, hc_net;
  logic ha_clk = 1'b0, hb_clk = 1'b0, hc_clk = 1'b0;
  assign ha_net = h_raw;
  assign hb_net = h_raw;
  assign hc_net = h_raw;
  force_rand_post_src_if #(2) ha_src (.clk(ha_clk));
  force_rand_post_src_if #(3) hb_src (.clk(hb_clk));
  force_rand_post_src_if #(4) hc_src (.clk(hc_clk));
  assign ha_src.data = 'z;
  assign hb_src.data = 'z;
  assign hc_src.data = 'z;
  force_rand_holder_a ha_obj = new;
  force_rand_holder_b hb_obj = new;
  force_rand_constrained hc_obj = new;
  always @(ha_net) void'(ha_obj.randomize());
  always @(hb_net) void'(hb_obj.randomize());
  always @(hc_net) void'(hc_obj.randomize());
  force_rand_hook0_child hac (.p(ha_net));
  force_rand_hook1_child hbc (.p(hb_net));
  force_rand_hook2_child hcc (.p(hc_net));
  initial begin
    #2;
    `checkh(ha_net, 7'h52);
    `checkh(hb_net, 7'h52);
    `checkh(hc_net, 7'h52);
  end

  // Forced in a testbench with classes, collapsing
  wire clk;
  wire [6:0] data;
  logic [6:0] seen;
  force_rand_clk_if ci (.clk(clk));
  force_rand_dut d (
      .clk(clk),
      .data(data),
      .seen(seen)
  );
  force_rand_clk_driver drv;
  int seed;
  int unrelated;
  always @(seen) unrelated = force_rand_other::run_phase(int'(seen));
  initial begin
    force_rand_item item;
    drv = new;
    drv.vif = ci;
    force_rand_pkg::components.push_back(drv);
    // A variable only a constraint reads is not randomized
    if (std::randomize(seed) with {seed != int'(d.h.ready);} == 0) $stop;
    force_rand_pkg::run_test();
    d.h.m_proxy.set_active();
    #1;
    `checkh(data, 7'bz);
    d.h.bus.cb.data <= 7'h5a;
    #20;
    `checkh(data, 7'h5a);
    `checkh(d.data, 7'h5a);
    `checkh(seen, 7'h5a);
    drv.items.get(item);
    `checkh(item.value[6:4], 3'h5);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
