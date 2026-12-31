// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Nets with drivers of a module and an interface at the interface's port, and one more

interface net_if (
    inout wire p,
    input logic oe
);
  assign p = oe ? 1'b1 : 1'bz;
endinterface

interface two_if (
    inout wire p,
    input logic oe
);
  assign p = oe ? 1'b1 : 1'bz;
endinterface

interface one_if (
    inout wire p
);
endinterface

module drv (
    output wire o,
    input logic oe
);
  assign o = oe ? 1'b0 : 1'bz;
endmodule

module t (
    input logic a,
    input logic b,
    input logic c,
    output logic q,
    output logic r,
    output logic s,
    output logic u
);
  wire n;
  net_if u_if (
      .p(n),
      .oe(a)
  );
  drv u_drv (
      .o(u_if.p),
      .oe(b)
  );
  assign n = c;
  assign q = n;

  // Two drivers, each enabled by its own, which may be on at once
  wire m;
  two_if u_two_if (
      .p(m),
      .oe(a)
  );
  drv u_two (
      .o(u_two_if.p),
      .oe(b)
  );
  assign r = m;

  // As before, one always on as its enable is tied at its pin
  wire k;
  two_if u_tied_if (
      .p(k),
      .oe(a)
  );
  drv u_tied (
      .o(u_tied_if.p),
      .oe(1'b1)
  );
  drv u_tied_net (
      .o(k),
      .oe(b)
  );
  assign s = k;

  // No warning with one
  wire j;
  one_if u_one_if (.p(j));
  drv u_one (
      .o(u_one_if.p),
      .oe(b)
  );
  assign u = j;
endmodule
