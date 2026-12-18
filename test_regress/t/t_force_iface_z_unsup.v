// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// Forces of z through an inout port of an interface that reach what has no enable paired with
// the force

interface leaf_if (
    inout wire [3:0] p
);
endinterface

// Connects part of its port to an interface inside it
interface slice_if (
    inout wire [7:0] p
);
  leaf_if c (.p(p[3:0]));
endinterface

// A net fed by a forced net and a driver of another strength
module strengths (
    input bit en,
    input bit k
);
  wire n;
  wire m;
  wand w;
  scalar_if s (.p(n));
  assign m = en ? n : 1'bz;
  assign (pull0, pull1) m = k;
  bufif1 (w, s.p, en);
  assign (weak0, weak1) w = k;
  initial force s.p = 1'bz;
endmodule

interface scalar_if (
    inout wire p
);
endinterface

module t;
  wire [7:0] n;
  slice_if i (.p(n));
  strengths u (
      1'b1,
      1'b1
  );
  initial begin
    force i.p = 8'bzzzz1111;
    $finish;
  end
endmodule
