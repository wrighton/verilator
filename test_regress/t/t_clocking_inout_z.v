// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Synchronous drives giving z, through an inout port of an interface, also through a virtual
// interface, and to a net and a variable of the clocking block's own module

interface ifc (
    input logic clk,
    inout wire [6:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface ifc_param (
    input logic clk,
    inout wire [6:0] data
);
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

class drv;
  virtual ifc vif;
  function new(virtual ifc v);
    vif = v;
  endfunction
  task drive(logic [6:0] v, logic off);
    @(posedge vif.clk);
    vif.cb.data <= off ? 'z : v;
  endtask
endclass

module t;
  logic clk = 0;
  always #5 clk = ~clk;

  localparam logic [6:0] ZV = 'z;
  logic en = 1'b0;
  logic [6:0] v = 7'h00;
  wire [6:0] n;
  assign n = en ? 7'h4b : 'z;
  ifc u (
      .clk(clk),
      .data(n)
  );

  wire [6:0] np;
  assign np = en ? 7'h4b : 'z;
  ifc_param up (
      .clk(clk),
      .data(np)
  );

  wire [6:0] nv;
  assign nv = en ? 7'h4b : 'z;
  ifc uv (
      .clk(clk),
      .data(nv)
  );
  virtual ifc vif = uv;

  wire [6:0] nc;
  assign nc = en ? 7'h4b : 'z;
  ifc uc (
      .clk(clk),
      .data(nc)
  );
  drv d;

  // verilator lint_off MULTIDRIVEN
  wire [6:0] nl;
  // verilator lint_on MULTIDRIVEN
  assign nl = en ? 7'h4b : 'z;
  clocking cbl @(posedge clk);
    output nl;
  endclocking

  logic [6:0] q;
  clocking cbq @(posedge clk);
    output q;
  endclocking

  initial begin
    d = new(uc);
    @(posedge clk);
    u.cb.data <= 7'h35;
    vif.cb.data <= 7'h35;
    cbl.nl <= 7'h35;
    @(posedge clk);
    #1;
    `checkh(n, 7'h35);
    `checkh(nv, 7'h35);
    `checkh(nl, 7'h35);
    // A constant
    u.cb.data <= 'z;
    vif.cb.data <= 'z;
    cbl.nl <= 'z;
    @(posedge clk);
    #1;
    `checkh(n, 7'bz);
    `checkh(nv, 7'bz);
    `checkh(nl, 7'bz);
    en = 1'b1;
    #1;
    `checkh(n, 7'h4b);
    `checkh(nv, 7'h4b);
    `checkh(nl, 7'h4b);
    en = 1'b0;
    // A value, then a parameter, the only z its clockvar is given
    up.cb.data <= 7'h21;
    @(posedge clk);
    #1;
    `checkh(np, 7'h21);
    up.cb.data <= ZV;
    @(posedge clk);
    #1;
    `checkh(np, 7'bz);
    // Some bits
    u.cb.data <= {3'bzzz, 4'h9};
    @(posedge clk);
    #1;
    `checkh(n, {3'bzzz, 4'h9});
    v = 7'h5a;
    u.cb.data <= {3'bzzz, v[3:0]};
    @(posedge clk);
    #1;
    `checkh(n, {3'bzzz, 4'ha});
    u.cb.data <= v;
    @(posedge clk);
    #1;
    `checkh(n, 7'h5a);
    u.cb.data[3:0] <= 4'bz;
    @(posedge clk);
    #1;
    `checkh(n, {3'b101, 4'bzzzz});
    // A condition
    v = 7'h52;
    u.cb.data <= en ? 'z : v;
    @(posedge clk);
    #1;
    `checkh(n, 7'h52);
    // To a variable
    cbq.q <= 7'h35;
    @(posedge clk);
    #1;
    `checkh(q, 7'h35);
    cbq.q <= 'z;
    @(posedge clk);
    #1;
    `checkh(q, 7'bz);
    // Through a virtual interface in a class
    d.drive(7'h1c, 1'b0);
    @(posedge clk);
    #1;
    `checkh(nc, 7'h1c);
    d.drive(7'h1c, 1'b1);
    @(posedge clk);
    #1;
    `checkh(nc, 7'bz);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
