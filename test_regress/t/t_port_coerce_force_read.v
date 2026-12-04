// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An input port its interface or module drives with a value that is never z, left unconnected,
// is forced and released through a hierarchical reference while a case comparison in its module
// reads it (IEEE 1800-2023 10.6.2, 11.4.6): the comparison sees the driven value, then the forced
// value, then the driven value again, and never a z

interface ifc (
    input wire [6:0] r
);
  logic [6:0] src = 7'h36;
  assign r = src;
  logic hit, hz;
  always_comb hit = (r === 7'h36);
  always_comb hz = (r === 7'bzzzzzzz);
endinterface

module sub (
    input wire [6:0] r,
    output logic hit,
    output logic hz
);
  logic [6:0] src = 7'h2a;
  assign r = src;
  always_comb hit = (r === 7'h2a);
  always_comb hz = (r === 7'bzzzzzzz);
endmodule

module t;
  ifc i (.r());
  logic mh, mz, nh, nz;
  sub m (
      .r(),
      .hit(mh),
      .hz(mz)
  );
  // verilator lint_off PINMISSING
  sub n (
      .hit(nh),
      .hz(nz)
  );
  // verilator lint_on PINMISSING

  initial begin
    #1;
    `checkh({i.hit, i.hz, mh, mz, nh, nz}, 6'b101010);
    force i.r = 7'h0d;
    force m.r = 7'h0e;
    force n.r = 7'h0f;
    #1;
    `checkh(i.r, 7'h0d);
    `checkh(m.r, 7'h0e);
    `checkh(n.r, 7'h0f);
    `checkh({i.hit, i.hz, mh, mz, nh, nz}, 6'b000000);
    release i.r;
    release m.r;
    release n.r;
    #1;
    `checkh(i.r, 7'h36);
    `checkh(m.r, 7'h2a);
    `checkh({i.hit, i.hz, mh, mz, nh, nz}, 6'b101010);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
