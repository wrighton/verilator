// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Variables an 'always_ff' writes, also written by another process (IEEE 1800-2023 9.2.2.4), so
// reported as BLKANDNBLK, as before

interface ff_ifc;
  logic x;
endinterface

interface other_ifc;
  logic y;
endinterface

class FfDrv;
  virtual ff_ifc vif;
  function void put(logic d);
    vif.x <= d;
  endfunction
endclass

module t (
    input clk,
    input logic [7:0] a,
    input logic b,
    output logic f,
    output logic g,
    output logic h,
    output logic k,
    output real r
);

  always_ff @(posedge clk) f <= a[1];
  always @(b) f = b;

  // Through a virtual interface, in a function the 'always_ff' calls
  ff_ifc ff_i ();
  FfDrv ff_d;
  initial begin
    ff_d = new;
    ff_d.vif = ff_i;
  end
  always_ff @(posedge clk) ff_d.put(a[2]);
  always @(b) ff_i.x = b;

  // Also written by a nonblocking assignment in another process
  always @(posedge clk) g <= a[3];
  always_ff @(posedge clk) g <= a[4];
  always @(b) g = b;

  // Through a function exported to a context DPI import the 'always_ff' calls
  export "DPI-C" function set_h;
  import "DPI-C" context function void call_set_h(input bit v);
  function void set_h(input bit v);
    h <= v;
  endfunction
  always_ff @(posedge clk) call_set_h(a[5]);
  always @(b) h = b;

  // In a function called by a task the 'always_ff' calls
  function automatic void put_k(logic d);
    k <= d;
  endfunction
  task automatic put_k_task(logic d);
    put_k(d);
  endtask
  always_ff @(posedge clk) put_k_task(a[6]);
  always @(b) k = b;

  // Through a virtual interface selecting another instance than the blocking assignment writes
  other_ifc other_i0 ();
  other_ifc other_i1 ();
  virtual other_ifc other_vif = other_i0;
  always_ff @(posedge clk) other_vif.y <= a[7];
  always @(b) other_i1.y = b;

  // A non-packed variable
  always @(posedge clk) r <= 1.0;
  always_ff @(posedge clk) r <= 2.0;
  always @(b) r = 3.0;

endmodule
