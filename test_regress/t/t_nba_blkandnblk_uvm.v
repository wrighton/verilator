// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Test requires command line be passed uvm_pkg.sv before this filename

// verilog_format: off
`define stop $stop
`define checkh(gotv, expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x (%s !== %s)\n", `__FILE__,`__LINE__, (gotv), (expv), `"gotv`", `"expv`"); `stop; end while(0);
// verilog_format: on

// A reset mirrored into one instance of an interface by an always procedure, another instance
// of which is continuously assigned, while a UVM driver updates the member through a virtual
// interface in its reset and run phases. The handle cannot legally select the continuously
// assigned instance (IEEE 1800-2023 6.5), so the procedure is kept from being combinational,
// and the nonblocking updates come last

interface rst_if;
  logic rst_n;
endinterface

package rst_pkg;
  import uvm_pkg::*;
  class rst_driver extends uvm_driver #(uvm_sequence_item);
    `uvm_component_utils(rst_driver)
    virtual rst_if vif;
    function new(string name = "rst_driver", uvm_component parent = null);
      super.new(name, parent);
    endfunction
    task reset_phase(uvm_phase phase);
      phase.raise_objection(this);
      vif.rst_n <= 1;
      #5 vif.rst_n <= 0;
      #5 vif.rst_n <= 1;
      phase.drop_objection(this);
    endtask
    task run_phase(uvm_phase phase);
      phase.raise_objection(this);
      #10 vif.rst_n <= 0;
      #5 vif.rst_n <= 1;
      #5 phase.drop_objection(this);
    endtask
  endclass
  class t_test extends uvm_test;
    `uvm_component_utils(t_test)
    rst_driver drv;
    function new(string name = "t_test", uvm_component parent = null);
      super.new(name, parent);
    endfunction
    function void build_phase(uvm_phase phase);
      drv = rst_driver::type_id::create("drv", this);
      if (!uvm_config_db#(virtual rst_if)::get(this, "", "vif", drv.vif)) `uvm_fatal("NOVIF", "no vif")
    endfunction
  endclass
endpackage

module t;
  import uvm_pkg::*;
  import rst_pkg::*;
  logic rst_n = 0;
  logic unoc_rst_n = 0;
  int checks = 0;
  rst_if i ();
  rst_if j ();

  always @(rst_n) i.rst_n = rst_n;
  assign j.rst_n = unoc_rst_n;

  initial begin
    uvm_config_db#(virtual rst_if)::set(null, "*", "vif", i);
    run_test("t_test");
  end

  initial begin
    #1 `checkh(i.rst_n, 1'b1);
    ++checks;
    #1 rst_n = 1;
    #1 `checkh(i.rst_n, 1'b1);
    ++checks;
    #3 `checkh(i.rst_n, 1'b0);
    ++checks;
    unoc_rst_n = 1;
    rst_n = 0;
    #1 `checkh(i.rst_n, 1'b0);
    `checkh(j.rst_n, 1'b1);
    ++checks;
    rst_n = 1;
    #1 `checkh(i.rst_n, 1'b1);
    ++checks;
  end

  final begin
    if (checks == 5) $write("*-* All Finished *-*\n");
  end
endmodule
