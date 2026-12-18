// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%b exp=%b\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// A force of a net of an interface that an interface inside it connects, and its release, with
// z bits, are seen on that net (IEEE 1800-2023 10.6.2)

interface leaf_if (
    inout wire [3:0] p
);
endinterface

interface outer_if;
  logic en = 1'b0;
  logic [3:0] d = 4'b0110;
  wire [3:0] m;
  assign m = en ? d : 'z;
  leaf_if c (.p(m));
  logic [3:0] f;
  logic take = 1'b0;
  always @(posedge take) force m = f;
  always @(negedge take) release m;
endinterface

module t;
  outer_if o ();
  wire [3:0] copy = o.m;
  initial begin
    #1;
    `checkb(o.m, 4'bzzzz);
    o.f = 4'b1010;
    o.take = 1'b1;
    #1;
    `checkb(o.m, 4'b1010);
    `checkb(copy, 4'b1010);
    o.en = 1'b1;
    #1;
    `checkb(o.m, 4'b1010);
    o.take = 1'b0;
    #1;
    `checkb(o.m, 4'b0110);
    o.en = 1'b0;
    #1;
    `checkb(o.m, 4'bzzzz);
    `checkb(copy, 4'bzzzz);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
