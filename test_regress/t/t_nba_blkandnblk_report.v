// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Variables still reported as BLKANDNBLK, as combinational logic writes parts nonblocking
// assignments update, also written by procedures under their own event control: those stay
// combinational too, for the same report as before, which the same waivers apply to

interface ifc4;
  logic [7:0] y;
endinterface

class ReportDrv;
  virtual ifc4 vif;
  function void set(logic v);
    vif.y[3] = v;
  endfunction
endclass

interface ifc;
  logic [7:0] x;
endinterface

module t (
    input clk,
    input logic n,
    input logic b,
    input logic c,
    output logic [7:0] q1,
    output logic [7:0] q2,
    output logic [7:0] q3,
    output logic [7:0] q4,
    output logic [7:0] q5
);

  // An 'always @*' writing another bit
  always @(b) q1[0] = b;
  always @* q1[1] = c;
  always @(posedge n) q1 <= {6'b0, ~c, ~b};

  // An 'always_comb' writing the same bit
  always @(b) q2[0] = b;
  always_comb q2[0] = c;
  always @(posedge n) q2[0] <= c;

  // A continuous assignment
  assign q3[7:4] = {4{c}};
  always @(b) q3[3:0] = {4{b}};
  always @(posedge n) q3 <= 8'h00;

  // A method called by combinational logic, writing through a virtual interface
  ifc4 i4 ();
  ReportDrv drv;
  initial begin
    drv = new;
    drv.vif = i4;
  end
  always @* drv.set(c);
  always @(b) i4.y[3] = b;
  always @(posedge n) i4.y <= 8'h00;
  assign q4 = i4.y;

  // A blocking assignment through a virtual interface
  ifc i0 ();
  virtual ifc vif = i0;
  always @(c) vif.x = {8{c}};
  always @(b) i0.x[1] = b;
  always @(posedge n) i0.x <= 8'h00;
  assign q5 = i0.x;

endmodule
