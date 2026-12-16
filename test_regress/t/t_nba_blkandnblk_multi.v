// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Variables written by a blocking assignment in an always procedure overlapping what a
// nonblocking assignment updates, and by another blocking assignment, from another procedure,
// to an overlapping part: reported as before, as no procedure writing them is kept from being
// combinational

interface ifc;
  logic [1:0] x;
endinterface

interface ifc2;
  logic [1:0] x;
endinterface

module t (
    input clk,
    input logic [7:0] a,
    input logic [7:0] b,
    input logic [7:0] d,
    output logic [7:0] v,
    output logic [3:0] w,
    output logic [7:0] u
);

  // A second, combinational, writer not overlapping the nonblocking assignment
  always @(a) v = a;
  always @(b) v[7:4] = b[3:0];
  always @(posedge clk) v[0] <= d[0];

  // A second writer also overlapping the nonblocking assignment
  always @(a) w[3:0] = a[3:0];
  always @(b) w[1] = b[1];
  always @(posedge clk) w[1] <= d[1];

  // A second, combinational, writer of parts starting below those of the first
  always @(a) u[7:4] = a[3:0];
  always @(b) u[5:0] = b[5:0];
  always @(posedge clk) u[7] <= d[3];

  // A second, combinational, writer through a virtual interface
  ifc i0 ();
  ifc i1 ();
  virtual ifc vh = i1;
  always @(a) i0.x = a[1:0];
  always @* vh.x[1] = b[2];
  always @(posedge clk) i0.x[0] <= d[2];

  // A combinational writer through a virtual interface of a part another instance updates by
  // a nonblocking assignment, so it is reported for each instance
  ifc2 i2 ();
  ifc2 i3 ();
  virtual ifc2 vh2 = i3;
  always @(a) i2.x[0] = a[3];
  always @(posedge clk) i2.x[0] <= d[4];
  always @(posedge clk) i3.x[1] <= d[5];
  always @* vh2.x[1] = b[4];

endmodule
