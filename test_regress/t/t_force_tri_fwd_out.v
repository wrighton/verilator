// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

`timescale 1ns / 1ps

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d: got=%h exp=%h\n", `__FILE__, `__LINE__, (gotv), (expv)); `stop; end while (0);
// verilog_format: on

// An output forwarding an inout port carries the drive state of the port's connection
module fwd_child (
    inout wire [6:0] p,
    output wire [6:0] seen
);
  assign seen = p;
endmodule

// An output forwarding a port of another instance carries that port's drive state
module fwd_peer (
    output wire [6:0] q
);
  assign q = t.c.p;
endmodule

module t;
  logic [6:0] raw = 7'h0f, rhs = 7'h00;
  logic en = 1;
  wire [6:0] n, seen, q;
  assign n = en ? raw : 7'bz;
  fwd_child c (
      .p(n),
      .seen(seen)
  );
  fwd_peer peer (.q(q));
  initial begin
    #1;
    `checkh(seen, 7'h0f);
    `checkh(seen === 7'bz, 1'b0);
    `checkh(q, 7'h0f);
    `checkh(q === 7'bz, 1'b0);
    en = 0;
    #1;
    `checkh(seen === 7'bz, 1'b1);
    `checkh(q === 7'bz, 1'b1);
    force n = rhs;
    #1;
    `checkh(seen, 7'h00);
    `checkh(seen === 7'bz, 1'b0);
    rhs = 7'h6c;
    #1;
    `checkh(seen, 7'h6c);
    `checkh(seen === 7'bz, 1'b0);
    release n;
    #1;
    `checkh(seen === 7'bz, 1'b1);
    raw = 7'h35;
    en = 1;
    #1;
    `checkh(seen, 7'h35);
    `checkh(seen === 7'bz, 1'b0);
    `checkh(q, 7'h35);
    `checkh(q === 7'bz, 1'b0);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
