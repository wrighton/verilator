// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Clocking block outputs write their targets, reached through hierarchy, an interface port or a
// struct member; the indices in the targets are only read

interface tgt_if;
  logic [3:0] v = 4'h1;
  logic [3:0] w = 4'h0;
  modport mp(output v, w);
endinterface

module leaf;
  logic [3:0] x = 4'h0;
  logic [3:0] y = 4'h0;
endmodule

module drv (
    tgt_if.mp o,
    input logic clk,
    input wire [1:0] sel
);
  // verilator lint_off UNUSEDSIGNAL
  clocking cb @(posedge clk);
    output ov = o.v;
    output owi = o.w[sel];
  endclocking
  // verilator lint_on UNUSEDSIGNAL
  initial begin
    cb.ov <= 4'h6;
    cb.owi <= 1'b1;
  end
endmodule

module t;
  typedef struct packed {
    logic [3:0] f;
    logic [6:0] g;
  } pair_t;

  logic clk = 0;
  logic [1:0] idx = 2;
  wire [1:0] sel = idx;
  pair_t s = '0;
  leaf u ();
  tgt_if i ();
  drv d (
      .o(i),
      .clk(clk),
      .sel(sel)
  );

  // verilator lint_off UNUSEDSIGNAL
  clocking cb @(posedge clk);
    output hx = u.x;
    output hyi = u.y[idx];
    output sf = s.f;
    output sgi = s.g[idx+1];
  endclocking
  // verilator lint_on UNUSEDSIGNAL

  initial begin
    cb.hx <= 4'h5;
    cb.hyi <= 1'b1;
    cb.sf <= 4'h9;
    cb.sgi <= 1'b1;
    #1 clk = 1;
    #1;
    `checkh(u.x, 4'h5);
    `checkh(u.y, 4'b0100);
    `checkh(s.f, 4'h9);
    `checkh(s.g, 7'b0001000);
    `checkh(i.v, 4'h6);
    `checkh(i.w, 4'b0100);
    `checkh(idx, 2'd2);
    `checkh(sel, 2'd2);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
