// DESCRIPTION: Verilator: Preserve the asymmetric interface I/O boundary
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

interface port_strength (
    inout wire value
);
  bit ea = 0;
  bit eb = 0;
  bit a = 0;
  bit b = 1;
  assign (weak0, pull1) value = ea ? a : 1'bz;
  assign (pull0, pull1) value = eb ? b : 1'bz;
endinterface

interface output_strength (
    input bit data,
    output wire value
);
  assign (weak0, strong1) value = data;
  assign (pull0, pull1) value = 1'b1;
endinterface

// Own drivers of a strength, with drivers across hierarchy
interface port_weak (
    inout wire [6:0] a,
    inout [6:0] b
);
  bit oe = 0;
  bit [6:0] v = 0;
  assign (weak0, weak1) a = oe ? v : 'z;
  assign (weak0, weak1) b = oe ? v : 'z;
endinterface

module ext_drv (
    port_weak w
);
  bit en = 0;
  bit [6:0] v = 0;
  assign w.a = en ? v : 'z;
  assign w.b = en ? v : 'z;
endmodule

module t;
  wire value;
  port_strength io (value);
  bit data = 0;
  wire output_value;
  output_strength output_io (
      data,
      output_value
  );
  // Lint-only: these writes retain the dynamic I/O driver shape, not a runtime oracle.
  wire [6:0] weak_a;
  wire [6:0] weak_b;
  port_weak weak_io (
      weak_a,
      weak_b
  );
  ext_drv weak_drv (weak_io);
  initial begin
    io.ea = 1;
    io.eb = 1;
  end
endmodule
