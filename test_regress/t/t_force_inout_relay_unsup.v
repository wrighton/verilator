// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Forces of an interface inout port joined through another interface's inout port to a
// connection that is not one plain net
interface leaf_if (
    inout wire [6:0] p
);
  initial force p = 7'h00;
endinterface

interface relay_if (
    inout wire [6:0] p
);
  leaf_if c (.p(p));
endinterface

interface driven_relay_if (
    inout wire [6:0] p
);
  assign p = 7'h35;
  leaf_if c (.p(p));
endinterface

// A net of an interface is not joined to an inout port of an interface inside it
interface local_net_if;
  wire [6:0] n = 7'h11;
  leaf_if c (.p(n));
endinterface

module relay_m (
    inout wire [6:0] q
);
  relay_if r (.p(q));
endmodule

module t;
  logic [6:0] raw = 7'h11;
  wire [13:0] wide;
  assign wide = {raw, raw};
  wire [6:0] net = raw;
  relay_if part (.p(wide[6:0]));
  driven_relay_if open (.p());
  relay_m mod (.q(net));
  local_net_if local_net ();
endmodule
