// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An inout port of an interface, connected to a net, driven by the output or inout port of a module
// connected to it, and by the interface and one inside it

interface leaf_if #(
    parameter int W = 4
) (
    inout wire [W-1:0] p
);
  logic oe = 1'b0;
  logic [W-1:0] dv = '0;
  assign p = oe ? dv : 'z;
endinterface

interface pass_if #(
    parameter int W = 4
) (
    inout wire [W-1:0] p
);
  leaf_if #(W) i (.p(p));
endinterface

interface outer_if #(
    parameter int W = 4
) (
    inout wire [W-1:0] p
);
  logic oe = 1'b0;
  logic [W-1:0] dv = '0;
  pass_if #(W) i (.p(p));
  assign p = oe ? dv : 'z;
endinterface

interface pull_if (
    inout tri1 [3:0] p
);
  leaf_if i (.p(p));
endinterface

module drv_out #(
    parameter int W = 4
) (
    output wire [W-1:0] o
);
  logic oe = 1'b0;
  logic [W-1:0] dv = '0;
  assign o = oe ? dv : 'z;
endmodule

module drv_inout (
    inout wire [3:0] o
);
  logic oe = 1'b0;
  logic [3:0] dv = '0;
  assign o = oe ? dv : 'z;
endmodule

module drv_wrap (
    output wire [3:0] o
);
  drv_out d (.o(o));
endmodule

module t;
  // Most nets have more than one driver, but only one is on at a time
  // verilator lint_off MULTIDRIVEN

  // Test: drivers in the interface inside, in the outer one, and in a module at its port
  wire [3:0] n_all;
  outer_if u_all (.p(n_all));
  drv_out d_all (.o(u_all.p));
  // Test: the same on more bits, the module before the interface
  wire [69:0] n_wide;
  drv_out #(70) d_wide (.o(u_wide.p));
  outer_if #(70) u_wide (.p(n_wide));
  // Test: two modules at the port of the interface inside, one through its own cell
  wire [3:0] n_deep;
  outer_if u_deep (.p(n_deep));
  drv_wrap d_deep (.o(u_deep.i.p));
  drv_inout e_deep (.o(u_deep.i.p));
  // Test: a pulled port
  wire [3:0] n_pull;
  pull_if u_pull (.p(n_pull));
  drv_inout d_pull (.o(u_pull.p));

  initial begin
    #1;
    `checkh(n_pull, 4'hf);
    u_all.i.i.oe = 1'b1;
    u_wide.i.i.oe = 1'b1;
    u_deep.i.i.oe = 1'b1;
    u_pull.i.oe = 1'b1;
    for (int i = 0; i < 4; ++i) begin
      u_all.i.i.dv = 4'h2 + 4'(i);
      u_wide.i.i.dv = 70'h2a_aaaa_aaaa_0000_0001 << i;
      u_deep.i.i.dv = 4'h9 - 4'(i);
      u_pull.i.dv = 4'h4 + 4'(i);
      #1;
      `checkh(n_all, 4'h2 + 4'(i));
      `checkh(u_all.p, 4'h2 + 4'(i));
      `checkh(u_all.i.i.p, 4'h2 + 4'(i));
      `checkh(n_wide, 70'h2a_aaaa_aaaa_0000_0001 << i);
      `checkh(u_wide.p, 70'h2a_aaaa_aaaa_0000_0001 << i);
      `checkh(n_deep, 4'h9 - 4'(i));
      `checkh(n_pull, 4'h4 + 4'(i));
    end
    // The modules drive instead
    u_all.i.i.oe = 1'b0;
    u_wide.i.i.oe = 1'b0;
    u_deep.i.i.oe = 1'b0;
    u_pull.i.oe = 1'b0;
    d_all.oe = 1'b1;
    d_wide.oe = 1'b1;
    d_deep.d.oe = 1'b1;
    d_pull.oe = 1'b1;
    for (int i = 0; i < 4; ++i) begin
      d_all.dv = 4'hf - 4'(i);
      d_wide.dv = 70'h15_5555_0000_1111_0003 << i;
      d_deep.d.dv = 4'h5 + 4'(i);
      d_pull.dv = 4'h3 - 4'(i);
      #1;
      `checkh(n_all, 4'hf - 4'(i));
      `checkh(u_all.p, 4'hf - 4'(i));
      `checkh(u_all.i.i.p, 4'hf - 4'(i));
      `checkh(n_wide, 70'h15_5555_0000_1111_0003 << i);
      `checkh(n_deep, 4'h5 + 4'(i));
      `checkh(u_deep.i.p, 4'h5 + 4'(i));
      `checkh(n_pull, 4'h3 - 4'(i));
      `checkh(u_pull.p, 4'h3 - 4'(i));
    end
    // The outer interface, and the other module
    d_all.oe = 1'b0;
    u_all.oe = 1'b1;
    u_all.dv = 4'ha;
    d_deep.d.oe = 1'b0;
    e_deep.oe = 1'b1;
    e_deep.dv = 4'hc;
    d_pull.oe = 1'b0;
    #1;
    `checkh(n_all, 4'ha);
    `checkh(u_all.i.p, 4'ha);
    `checkh(n_deep, 4'hc);
    `checkh(n_pull, 4'hf);
    `checkh(u_pull.p, 4'hf);

    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
