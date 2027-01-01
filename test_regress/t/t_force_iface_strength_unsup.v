// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// With a force of an inout port of an interface, drivers with a strength, pulls, and gates passing
// one on, of ports joined to inout ports of interfaces, whichever port is forced

interface weak_if (
    inout wire p
);
  assign (weak0, weak1) p = 1'b1;
endinterface

interface highz_if (
    inout wire p
);
  assign (highz0, pull1) p = 1'b1;
endinterface

interface part_if (
    inout wire [1:0] p
);
  wire other;
  assign (weak0, weak1) {other, p[0]} = 2'b11;
endinterface

interface empty_if (
    inout wire p
);
endinterface

// In the innermost interface
interface inner_if (
    inout wire p
);
  highz_if c (.p(p));
endinterface

interface inner_part_if (
    inout wire [1:0] p
);
  part_if c (.p(p));
endinterface

// Beside one without a driver
interface beside_if (
    inout wire p
);
  weak_if a (.p(p));
  empty_if b (.p(p));
endinterface

// Between the innermost interface and the outer one
interface middle_if (
    inout wire p
);
  assign (weak0, weak1) p = 1'b1;
  empty_if c (.p(p));
endinterface

interface outer_if (
    inout wire p
);
  middle_if c (.p(p));
endinterface

// Of a module
module weak_m (
    inout wire p
);
  assign (weak0, weak1) p = 1'b1;
endmodule

module pull_m (
    inout wire p
);
  empty_if a (.p(p));
  pullup (p);
endmodule

module beside_m (
    inout wire p
);
  empty_if a (.p(p));
  weak_m b (.p(p));
endmodule

module gate_m (
    inout wire p
);
  wire d;
  logic on = 1'b1;
  assign (weak0, weak1) d = 1'b1;
  empty_if a (.p(p));
  nmos (p, d, on);
endmodule

// Joined by an alias, and in part
module alias_m (
    inout wire p
);
  wire n;
  alias n = p;
  empty_if a (.p(p));
  assign (pull0, pull1) n = 1'b1;
endmodule

// On a net, in a module
module highz_m (
    output wire p
);
  assign (highz0, weak1) p = 1'b1;
endmodule

module slice_m (
    inout wire [1:0] p
);
  weak_if a (.p(p[0]));
endmodule

module t;
  wire n = 1'b0;
  wire [1:0] part = 2'b00;
  wire beside = 1'b0;
  wire middle = 1'b0;
  wire pull = 1'b0;
  wire module_beside = 1'b0;
  wire gate = 1'b0;
  wire aliased = 1'b0;
  wire [1:0] slice = 2'b00;
  wire other = 1'b0;
  wire net = 1'b0;
  wire net_gate = 1'b0;
  wire d;
  logic on = 1'b1;
  assign (pull0, pull1) d = 1'b1;
  inner_if i (.p(n));
  inner_part_if i_part (.p(part));
  beside_if i_beside (.p(beside));
  outer_if i_middle (.p(middle));
  pull_m m_pull (.p(pull));
  beside_m m_beside (.p(module_beside));
  gate_m m_gate (.p(gate));
  alias_m m_alias (.p(aliased));
  slice_m m_slice (.p(slice));
  empty_if i_other (.p(other));
  empty_if i_net (.p(net));
  highz_m m_net (.p(net));
  empty_if i_net_gate (.p(net_gate));
  pmos (net_gate, d, !on);
  initial force i_other.p = 1'b1;
endmodule
