// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// In a design with a force of an inout port of an interface, a force of a net of another
// interface it does not reach, which joins a driver that may be z, or keeps its value after a
// release of a net only it drives

interface port_if (
    inout wire [3:0] p
);
endinterface

interface net_if;
  wire [3:0] own;
  wire [3:0] outside;
  wire [3:0] undriven;
  logic on = 1;
  assign own = on ? 4'h6 : 4'bz;
endinterface

module driver (
    input wire on,
    output wire [3:0] o
);
  assign o = on ? 4'h6 : 4'bz;
endmodule

module t;
  wire [3:0] n;
  assign n = 4'h1;
  port_if i (.p(n));
  net_if j ();
  driver d (
      .on(1'b1),
      .o(j.outside)
  );
  initial begin
    force i.p = 4'h2;
    force j.own = 4'h9;
    force j.outside = 4'h9;
    force j.undriven = 4'h9;
    release j.own;
    release j.undriven;
  end
endmodule
