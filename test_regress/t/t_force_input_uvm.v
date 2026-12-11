// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0


// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got='h%x exp='h%x\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// A force of a kindless input port, through a bound harness, to a net the clocking block of a
// nested interface drives collapses in a UVM testbench: the clock comes from a generator in an
// interface through a selection by values a configuration object writes through a virtual
// interface, from initialize() and post_randomize() in the build phase of an environment, run by
// run_test() from an initial block. An interface monitor randomizes a packet with its own
// post_randomize and initialize() and writes an analysis port, a reference model's initialize()
// runs on the forced net, and a final block reports: all design code reaching methods of the
// same names.
interface force_uvm_clk_if (
    output wire clk
);
  logic free_running_clk;
  int high = 4, low = 6;
  bit clk_en;
  logic idle_value;
  // The delays are known only at run time, which ZERODLY reports
  // verilator lint_off ZERODLY
  always @(high, low) begin
    free_running_clk = 1'b0;
    forever begin
      #(high) free_running_clk = 1'b1;
      #(low) free_running_clk = 1'b0;
    end
  end
  // verilator lint_on ZERODLY
  assign clk = (clk_en == 1) ? free_running_clk : idle_value;
endinterface

interface force_uvm_bus_if (
    input logic aclk
);
  wire [6:0] data;
  clocking cb @(posedge aclk);
    output data;
  endclocking
endinterface

interface force_uvm_wrap_if (
    input logic clk,
    input wire [6:0] data
);
  force_uvm_bus_if bus (.aclk(clk));
  bit active = 1'b0;
  assign bus.data = active ? 'z : data;
  initial begin
    wait (active === 1'b1);
    force data = bus.data;
  end
endinterface

module force_uvm_dut (
    input clk,
    input [6:0] data,
    output logic [6:0] seen
);
  always_ff @(posedge clk) seen <= data;
endmodule

bind force_uvm_dut force_uvm_wrap_if h (.*);

// An interface monitor writing to an analysis port and randomizing a packet with its own
// post_randomize
interface force_uvm_mon_if (
    input logic clk,
    input logic [6:0] seen
);
  import uvm_pkg::*;
  class seen_item extends uvm_object;
    `uvm_object_utils(seen_item)
    rand bit [6:0] value;
    int sequence_id;
    function new(string name = "seen_item");
      super.new(name);
    endfunction
    function void post_randomize();
      ++sequence_id;
    endfunction
    virtual function void initialize();
      sequence_id = 0;
    endfunction
  endclass
  uvm_analysis_port #(int) seen_ap = new("seen_ap", null);
  seen_item pkt = new;
  always @(posedge clk) begin
    void'(pkt.randomize());
    pkt.initialize();
    seen_ap.write(int'(seen));
  end
endinterface

module t;
  import uvm_pkg::*;

  class clock_cfg extends uvm_object;
    `uvm_object_utils(clock_cfg)
    virtual force_uvm_clk_if vif;
    uvm_active_passive_enum activity = UVM_ACTIVE;
    function new(string name = "clock_cfg");
      super.new(name);
    endfunction
    rand int unsigned settle;
    function void post_randomize();
      vif.idle_value = 1'b0;
    endfunction
    virtual function void initialize();
      if (activity == UVM_PASSIVE) begin
        vif.clk_en = 1'b0;
        vif.idle_value = 1'bz;
      end else begin
        vif.high = 5;
        vif.low = 5;
        vif.clk_en = 1'b1;
        vif.idle_value = 1'b0;
      end
    endfunction
  endclass

  class env extends uvm_env;
    `uvm_component_utils(env)
    clock_cfg cfg;
    function new(string name, uvm_component parent = null);
      super.new(name, parent);
    endfunction
    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      cfg = clock_cfg::type_id::create("cfg");
      if (!uvm_config_db#(virtual force_uvm_clk_if)::get(this, "", "clock_if", cfg.vif)) begin
        `uvm_fatal("CFG", "No clock interface")
      end
      if (!cfg.randomize()) `uvm_fatal("CFG", "Randomization failed")
      cfg.initialize();
    endfunction
  endclass

  class test extends uvm_test;
    `uvm_component_utils(test)
    env m_env;
    function new(string name, uvm_component parent = null);
      super.new(name, parent);
    endfunction
    virtual function void build_phase(uvm_phase phase);
      super.build_phase(phase);
      m_env = env::type_id::create("m_env", this);
    endfunction
    virtual task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      #30;
      phase.drop_objection(this);
    endtask
  endclass

  wire clk;
  wire [6:0] data;
  logic [6:0] seen;
  // Classes with methods of the same name as the configuration's, run by design code
  class refmodel;
    int checked;
    virtual function void initialize();
      checked = 0;
    endfunction
  endclass
  refmodel rm = new;
  always @(data) rm.initialize();
  force_uvm_mon_if mon (
      .clk(clk),
      .seen(seen)
  );
  final uvm_report_server::get_server().report_summarize();
  force_uvm_clk_if ci (.clk(clk));
  force_uvm_dut d (
      .clk(clk),
      .data(data),
      .seen(seen)
  );

  initial begin
    uvm_config_db#(virtual force_uvm_clk_if)::set(null, "*", "clock_if", ci);
    run_test("test");
  end

  initial begin
    d.h.active = 1;
    #1;
    `checkh(data, 7'bz);
    d.h.bus.cb.data <= 7'h5a;
    #20;
    `checkh(data, 7'h5a);
    `checkh(d.data, 7'h5a);
    `checkh(seen, 7'h5a);
    $write("*-* All Finished *-*\n");
  end
endmodule
