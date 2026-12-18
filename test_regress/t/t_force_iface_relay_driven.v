// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Relayed interface inout ports of which one has a driver outside its interface, and a task of
// the inner interface with a force. Interfaces of their own, as a port is one for all instances.

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// The outer port is driven
interface a_inner_ifc (
    inout wire [3:0] p
);
  task force_p();
    force p = 4'h6;
  endtask
endinterface

interface a_relay_ifc (
    inout wire [3:0] p
);
  a_inner_ifc i (.p(p));
endinterface

// The inner port is driven
interface b_inner_ifc (
    inout wire [3:0] p
);
  task force_p();
    force p = 4'h0;
  endtask
endinterface

interface b_relay_ifc (
    inout wire [3:0] p
);
  b_inner_ifc i (.p(p));
endinterface

module b_driver (
    b_inner_ifc x
);
  logic [3:0] data = 4'h9;
  logic oe = 0;
  assign x.p = oe ? data : 'z;
endmodule

// Two levels
interface c_inner_ifc (
    inout wire [3:0] p
);
  task force_p();
    force p = 4'h6;
  endtask
endinterface

interface c_middle_ifc (
    inout wire [3:0] p
);
  c_inner_ifc i (.p(p));
endinterface

interface c_relay_ifc (
    inout wire [3:0] p
);
  c_middle_ifc i (.p(p));
endinterface

module t;
  wire [3:0] a_net;
  wire [3:0] b_net;
  wire [3:0] c_net;
  logic [3:0] data = 4'h9;
  logic oe = 0;
  logic [3:0] seen;

  a_relay_ifc a (.p(a_net));
  assign a.p = oe ? data : 'z;

  b_relay_ifc b (.p(b_net));
  b_driver b_u (.x(b.i));

  c_relay_ifc c (.p(c_net));
  assign c.p = oe ? data : 'z;

  initial begin
    #1;
    `checkh(a.i.p, 4'bzzzz);
    if (a.i.p === 4'b0000) `stop;
    case (a.i.p)
      4'bzzzz: ;
      default: `stop;
    endcase
    if (c.i.i.p === 4'b0000) `stop;
    case (c.i.i.p)
      4'bzzzz: ;
      default: `stop;
    endcase
    b.i.force_p();
    #1;
    `checkh(b.p, 4'h0);
    // As before, a force that stands only in tasks gives the port it names the value, not those
    // joined to it
    a.i.force_p();
    c.i.i.force_p();
    #1;
    seen = a.i.p;
    `checkh(seen, 4'h6);
    seen = c.i.i.p;
    `checkh(seen, 4'h6);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
