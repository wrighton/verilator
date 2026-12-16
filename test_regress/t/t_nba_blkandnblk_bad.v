// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Wilson Snyder
// SPDX-License-Identifier: CC0-1.0

// Variables an 'always_ff' writes, also written by another process (IEEE 1800-2023 9.2.2.4), or
// an 'always' with no event control writes, so reported as BLKANDNBLK, as before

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
    output real r,
    output logic [39:0] o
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

  // A part of an element, also written by an exact overlap with another process's
  // nonblocking assignment
  bit [1:0] cx[2];
  bit cq;
  always @(b) begin
    cx[0][0] = b;
    cq = b;
  end
  always_ff @(posedge clk) cx[0][0] <= a[0];
  always @(posedge clk) cq <= a[1];

  // A member of an unpacked structure, in the other order
  struct {
    logic [3:0] f;
    logic [3:0] g;
  } cs;
  logic cr;
  always @(b) begin
    cr = b;
    cs.f = {4{b}};
  end
  always_ff @(posedge clk) cs.f <= a[3:0];
  always @(posedge clk) cr <= a[2];

  // In an override of the virtual function the 'always_ff' calls
  logic [7:0] vv;
  class VBase;
    virtual function void put(logic [7:0] d);
    endfunction
  endclass
  class VDrv extends VBase;
    virtual function void put(logic [7:0] d);
      vv <= d;
    endfunction
  endclass
  VBase v_o;
  initial begin
    VDrv v_d;
    v_d = new;
    v_o = v_d;
  end
  always_ff @(posedge clk) v_o.put(a);
  always @(b) vv = {8{b}};

  // In an 'always' with no event control, which runs again whenever it finishes
  logic [7:0] fr;
  always begin
    @(posedge clk);
    fr[3:2] <= a[1:0];
  end
  always @(posedge clk) fr[1:0] <= a[3:2];
  always @(b) fr[3:0] = {4{b}};

  // In a method of a class an 'always' with no event control calls
  logic [7:0] fc;
  class FcDrv;
    static function void put(logic [1:0] d);
      fc[3:2] <= d;
    endfunction
  endclass
  always begin
    @(posedge clk);
    FcDrv::put(a[1:0]);
  end
  always @(posedge clk) fc[1:0] <= a[3:2];
  always @(b) fc[3:0] = {4{b}};

  // In an 'always @*' with a timing control of its own, which runs as an 'always' with no event
  // control
  logic [7:0] st;
  always @* begin
    @(posedge clk);
    st[3:2] <= a[1:0];
  end
  always @(posedge clk) st[1:0] <= a[3:2];
  always @(b) st[3:0] = {4{b}};

  assign o = {cx[0], cq, cs.f, cr, vv, fr, st, fc};

endmodule
