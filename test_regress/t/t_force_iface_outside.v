// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// In a design with a force of an inout port of an interface, a force of a net of another
// interface it does not reach works where all of its drivers are always on, in the instance it is
// of, or where it is not released

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got=%0x exp=%0x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

interface port_if (
    inout wire [3:0] p
);
endinterface

interface net_if;
  wire [3:0] a;
  wire [3:0] b;
endinterface

interface own_if;
  wire [3:0] a;
  logic [3:0] data = 4'h6;
  assign a = data;
endinterface

module driver (
    input wire [3:0] i,
    output wire [3:0] o
);
  assign o = i;
endmodule

module t;
  logic [3:0] data = 4'h6;
  wire [3:0] n;
  assign n = 4'h1;
  port_if i (.p(n));
  net_if by_assign ();
  net_if by_output ();
  net_if undriven ();
  own_if own ();
  assign by_assign.a = data;
  driver d (
      .i(data),
      .o(by_output.b)
  );

  initial begin
    #1;
    force i.p = 4'h2;
    force by_assign.a = 4'h9;
    force by_output.b = 4'ha;
    force own.a = 4'hb;
    force undriven.b = 4'hc;
    #1;
    `checkh(n, 4'h2);
    `checkh(by_assign.a, 4'h9);
    `checkh(by_output.b, 4'ha);
    `checkh(own.a, 4'hb);
    `checkh(undriven.b, 4'hc);
    data = 4'h5;
    own.data = 4'h4;
    #1;
    `checkh(by_assign.a, 4'h9);
    `checkh(by_output.b, 4'ha);
    `checkh(own.a, 4'hb);
    release by_assign.a;
    release by_output.b;
    release own.a;
    release i.p;
    #1;
    `checkh(by_assign.a, 4'h5);
    `checkh(by_output.b, 4'h5);
    `checkh(own.a, 4'h4);
    `checkh(n, 4'h1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
