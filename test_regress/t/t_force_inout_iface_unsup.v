// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// A forced inout port of an interface, which another module drives through the interface
interface force_iface (
    inout wire [6:0] p
);
  initial force p = 7'h00;
endinterface

module force_iface_driver (
    force_iface i,
    input logic [6:0] d
);
  assign i.p = d;
endmodule

module t;
  logic [6:0] raw = 7'h11;
  wire [6:0] net;
  force_iface iface (.p(net));
  force_iface_driver driver (
      .i(iface),
      .d(raw)
  );
endmodule
