// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// A pull drives with pull strength, so it overrides weaker drivers and loses to stronger
// ones (IEEE 1800-2023 28.11, 28.12)

module leaf (
    inout wire [2:0] p
);
  wire [2:0] q = p;
endmodule

module t;
  logic en = 1'b1;

  wire a;  // pull1 beats weak0
  assign (weak0, weak1) a = 1'b0;
  pullup (a);

  wire b;  // strong0 beats pull1
  assign (strong0, strong1) b = 1'b0;
  pullup (b);

  wire c;  // pull0 beats weak1
  assign (weak0, weak1) c = 1'b1;
  pulldown (c);

  wire d;  // supply1 when enabled, else the pull
  assign (supply0, supply1) d = en ? 1'b0 : 1'bz;
  pullup (d);

  wire e;  // The pull whether or not the weak driver is enabled
  assign (weak0, weak1) e = en ? 1'b0 : 1'bz;
  pullup (e);

  wire g;  // A weak pull alone
  pullup (weak1) (g);

  wire [2:0] f;  // Strong when enabled; else pull1 on bit 2 beats weak0, bits 1:0 weak0
  assign f = en ? 3'b011 : 3'bzzz;
  assign (weak0, weak1) f = 3'b000;
  pullup (f[2]);
  leaf u (f);

  initial begin
    #1;
    `checkh(a, 1'b1);
    `checkh(b, 1'b0);
    `checkh(c, 1'b0);
    `checkh(d, 1'b0);
    `checkh(e, 1'b1);
    `checkh(g, 1'b1);
    `checkh(f, 3'b011);
    `checkh(u.q, 3'b011);
    en = 1'b0;
    #1;
    `checkh(d, 1'b1);
    `checkh(e, 1'b1);
    `checkh(f, 3'b100);
    `checkh(u.q, 3'b100);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
