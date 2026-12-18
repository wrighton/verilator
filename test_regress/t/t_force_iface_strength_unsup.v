// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Forces of inout ports of interfaces joined to one with a driver strength, between the innermost
// interface and the outer one

interface inner_if (
    inout wire p
);
endinterface

interface middle_if (
    inout wire p
);
  assign (weak0, weak1) p = 1'b1;
  inner_if c (.p(p));
endinterface

interface outer_if (
    inout wire p
);
  middle_if c (.p(p));
endinterface

// Also where the outer port is of a module
module sub (
    inout wire p
);
  middle_if c (.p(p));
  initial force c.p = 1'b0;
endmodule

module t;
  wire n = 1'b0;
  wire m = 1'b0;
  outer_if outer (.p(n));
  sub sub (.p(m));
  initial begin
    force outer.p = 1'b1;
    force outer.c.c.p = 1'b1;
    release outer.c.p;
  end
endmodule
