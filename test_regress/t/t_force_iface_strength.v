// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Forces of inout ports of interfaces joined to one with a strong driver written as such, and to
// one driven by a net that has a driver with a strength; and on a net with a weak driver, and a
// gate of a net with a strong one

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface strong_if (
    inout wire [3:0] p
);
  logic on = 0;
  assign (strong0, strong1) p = on ? 4'h5 : 4'bz;
endinterface

interface net_if (
    inout wire [3:0] p
);
  logic [3:0] data = 4'h3;
  wire [3:0] n;
  assign (weak0, weak1) n = data;
  assign p = n;
endinterface

interface strong_outer_if (
    inout wire [3:0] p
);
  strong_if c (.p(p));
endinterface

interface net_outer_if (
    inout wire [3:0] p
);
  net_if c (.p(p));
endinterface

interface port_if (
    inout wire [3:0] p
);
endinterface

module weak_m (
    inout wire [3:0] p
);
  assign (weak0, weak1) p = 4'h7;
endmodule

module t;
  logic on = 1;
  wire [3:0] a;
  assign a = on ? 4'h9 : 4'bz;
  strong_outer_if i (.p(a));
  wire [3:0] b;
  net_outer_if j (.p(b));

  // On the net
  wire [3:0] c;
  logic [3:0] c_data = 4'h9;
  logic gate_on = 0;
  port_if k (.p(c));
  weak_m m (.p(c));
  wire [3:0] d;
  assign d = c_data;
  nmos g[3:0] (c, d, gate_on);

  initial begin
    #1;
    `checkh(c, 4'h7);
    gate_on = 1;
    #1;
    `checkh(c, 4'h9);
    force k.p = 4'h2;
    #1;
    `checkh(c, 4'h2);
    c_data = 4'h8;
    release k.p;
    #1;
    `checkh(c, 4'h8);
    gate_on = 0;
    #1;
    `checkh(c, 4'h7);
    `checkh(a, 4'h9);
    `checkh(b, 4'h3);
    force i.p = 4'h6;
    force j.c.p = 4'hc;
    #1;
    `checkh(a, 4'h6);
    `checkh(i.c.p, 4'h6);
    `checkh(b, 4'hc);
    `checkh(j.p, 4'hc);
    on = 0;
    i.c.on = 1;
    j.c.data = 4'ha;
    #1;
    `checkh(a, 4'h6);
    `checkh(b, 4'hc);
    release i.p;
    release j.c.p;
    #1;
    `checkh(a, 4'h5);
    `checkh(b, 4'ha);
    j.c.data = 4'h7;
    #1;
    `checkh(b, 4'h7);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
