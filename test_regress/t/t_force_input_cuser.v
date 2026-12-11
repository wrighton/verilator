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

// A force of an input port to a net a clocking block drives, which would collapse, remains
// separate in a design with $c code, which may write any variable
interface force_cuser_src_if (
    input logic clk
);
  wire [6:0] data;
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface force_cuser_wrap_if (
    input logic clk,
    input wire [6:0] data
);
  force_cuser_src_if src (.clk(clk));
  bit active = 1'b0;
  assign src.data = active ? 'z : data;
  initial begin
    wait (active === 1'b1);
    force data = src.data;
  end
endinterface

module t;
  logic clk = 0;
  logic [6:0] raw = 7'h7f;
  wire [6:0] net;
  assign net = raw;
  force_cuser_wrap_if w (
      .clk(clk),
      .data(net)
  );
  initial begin
`ifdef VERILATOR
    $c("/* user code */");
`endif
    w.active = 1;
    #1;
    `checkh(net, 7'h7f);
    `checkh(w.data, 7'bz);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
