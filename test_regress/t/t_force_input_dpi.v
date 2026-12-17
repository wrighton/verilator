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

// A force of an input port to a net a clocking block drives remains separate where its clock
// comes from a DPI import, whose code is not followed, or is gated by a variable a DPI export
// writes, which the C code of a DPI import code other than testbench code calls may call
import "DPI-C" function bit force_dpi_gate(bit c);

interface force_dpi_src_if #(
    parameter int ID = 0
) (
    input logic clk
);
  wire [6:0] data;
  clocking cb @(posedge clk);
    output data;
  endclocking
endinterface

interface force_dpi_wrap_if (
    input logic tb_clk,
    input wire [6:0] data
);
  wire clk;
  assign clk = force_dpi_gate(tb_clk);
  force_dpi_src_if #(0) src (.clk(clk));
  bit active = 1'b0;
  assign src.data = active ? 'z : data;
  initial begin
    wait (active === 1'b1);
    force data = src.data;
  end
endinterface

interface force_dpi_export_if (
    input logic tb_clk,
    input wire [6:0] data
);
  bit en;
  wire clk;
  function void force_dpi_set_en();
    en = 1'b1;
  endfunction
  export "DPI-C" function force_dpi_set_en;
  initial force_dpi_set_en();
  assign clk = tb_clk & en;
  force_dpi_src_if #(1) src (.clk(clk));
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
  force_dpi_wrap_if w (
      .tb_clk(clk),
      .data(net)
  );
  wire [6:0] enet;
  assign enet = raw;
  force_dpi_export_if e (
      .tb_clk(clk),
      .data(enet)
  );
  initial begin
    w.active = 1;
    e.active = 1;
    #1;
    `checkh(net, 7'h7f);
    `checkh(w.data, 7'bz);
    `checkh(enet, 7'h7f);
    `checkh(e.data, 7'bz);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
