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

// A forced input port read by an instance below it into a net with another, tristate driver
// verilator lint_off MULTIDRIVEN
module reader (
    input wire [6:0] d
);
  bit off;
  wire [6:0] m;
  assign m = d;
  assign m = off ? 7'h00 : 'z;
endmodule
// verilator lint_on MULTIDRIVEN

// Passes the port down to a reader
module relay (
    input wire [6:0] d
);
  reader r (d);
endmodule

// Forced to a tristate net a clocking block drives, read two instances below
module leaf_net (
    input wire [6:0] p,
    input bit clk
);
  logic [6:0] sample;
  wire [6:0] rhs = sample[6] ? 'z : sample;
  clocking cb @(posedge clk);
    output sample;
  endclocking
  relay y (p);
  initial begin
    #1 cb.sample <= 7'h2a;
    #1 force p = rhs;
    #2 release p;
  end
endmodule

module src (
    input bit clk
);
  logic [6:0] v;
  clocking cb @(posedge clk);
    output v;
  endclocking
endmodule

// Forced through a hierarchical reference, by a force that does not run
module leaf_xref (
    input wire [6:0] p,
    input bit clk,
    input bit go
);
  src s (clk);
  reader r (p);
  initial #2 if (go) force p = s.v;
endmodule

module t;
  bit clk;
  initial forever #0.5 clk = !clk;
  logic [6:0] raw = 7'h11;
  wire [6:0] nn = raw;
  wire [6:0] nx = raw;
  leaf_net ln (
      nn,
      clk
  );
  leaf_xref lx (
      nx,
      clk,
      1'b0
  );
  initial begin
    #1.2;
    `checkh(ln.y.r.m, 7'h11);
    `checkh(lx.r.m, 7'h11);
    #2;
    `checkh(ln.y.r.m, 7'h2a);
    `checkh(lx.r.m, 7'h11);
    #2;
    `checkh(ln.y.r.m, 7'h11);
    `checkh(lx.r.m, 7'h11);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
