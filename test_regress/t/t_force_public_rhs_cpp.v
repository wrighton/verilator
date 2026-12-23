// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkd(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0d exp=%0d\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0)
// verilog_format: on

// A force keeps following its value (IEEE 1800-2023 10.6.2), until a force from C++ (by the
// .cpp, at 3 ns) overrides it, and value change callbacks see it change

`timescale 1ns / 1ns

module t (
    input logic clk_in
);
  // A force applied again on each change of its value, of a variable driven from a top-level
  // input, is seen by value change callbacks, whose rising edges the .cpp counts
  int vpi_rises /*verilator public_flat_rw*/ = 0;
  logic ysrc = 1'b0;
  always #1 ysrc = ~ysrc;
  logic y /*verilator public_flat_rw*/;
  assign y = clk_in;  // The .cpp holds clk_in at 0
  bit en = 1'b0;
  always @(en or ysrc) if (en) force y = ysrc;
  int edges = 0;
  always @(posedge y) ++edges;
  initial begin
    #5 en = 1'b1;
    #49 `checkd(edges, 25);  // 54 ns: no edge of ysrc at this time
    `checkd(vpi_rises, 25);
  end

  // A force from C++ to values all bits do not have overrides all bits, until a later force in
  // code takes some back. The .cpp forces 'hcc.
  logic [7:0] xsrc = 8'h11;
  logic [7:0] xdrv = 8'h40;
  logic [7:0] x /* verilator forceable */;
  assign x = xdrv;
  initial begin
    #1 force x = xsrc;
    #1 xsrc = 8'h33;
    #1 `checkh(x, 8'h33);
    #2 xsrc = 8'h5a;
    #2 `checkh(x, 8'hcc);
    #1 force x[3:0] = xsrc[3:0];
    #1 xsrc = 8'h96;
    #2 `checkh(x, 8'hc6);
  end

  // A force from C++ leaving bits at the values they have keeps those bits forced in code. The
  // .cpp forces 'h3c.
  logic [7:0] zsrc = 8'h0f;
  logic [7:0] zdrv = 8'h40;
  logic [7:0] z /* verilator forceable */;
  assign z = zdrv;
  initial begin
    #1 force z = zsrc;
    #4 zsrc = 8'hc3;
    #2 `checkh(z, 8'hf0);
  end

  // A force from C++ that also sets the VPI-forced bits overrides all bits. The .cpp forces
  // 'h3c.
  logic [7:0] wsrc = 8'h0f;
  logic [7:0] wdrv = 8'h40;
  logic [7:0] w /* verilator forceable */;
  assign w = wdrv;
  initial begin
    #1 force w = wsrc;
    #4 wsrc = 8'hc3;
    #2 `checkh(w, 8'h3c);
  end

  // A force from C++ of bits the design does not force yet stays, also as the value of a later
  // force of other bits changes. The .cpp forces all bits to 1.
  logic [3:0] usrc = 4'h5;
  logic [39:0] udrv = 40'h40;
  logic [39:0] u /* verilator forceable */;
  assign u = udrv;
  initial begin
    #5 force u[3:0] = usrc;
    #1 `checkh(u, 40'hff_ffff_fff5);
    usrc = 4'h3;
    #1 `checkh(u, 40'hff_ffff_fff3);
  end

  initial begin
    #60;
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
