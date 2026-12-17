// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkb(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='b%x exp='b%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Wired nets with several drivers of a bit and a bit no driver drives, pulled or not, which are
// forced, delayed, or an output port, also connected to an element of an array

module child (
    input logic a,
    input logic b,
    output wand [1:0] o
);
  pullup (o[1]);
  assign o[0] = a;
  assign o[0] = b;
endmodule

module child_unpulled (
    input logic a,
    input logic b,
    output wand [1:0] o
);
  assign o[0] = a;
  assign o[0] = b;
endmodule

module t;
  logic a = 1'b1;
  logic b = 1'b1;
  logic f = 1'b0;

  wand [1:0] forced;
  pullup (forced[1]);
  assign forced[0] = a;
  assign forced[0] = b;

  wand [1:0] #1 delayed;
  pullup (delayed[1]);
  assign delayed[0] = a;
  assign delayed[0] = b;

  wire [1:0] q;
  child u (
      .a(a),
      .b(b),
      .o(q)
  );

  wand [1:0] forced_unpulled;
  assign forced_unpulled[0] = a;
  assign forced_unpulled[0] = b;

  wand [1:0] #(1, 2) delayed_unpulled;
  assign delayed_unpulled[0] = a;
  assign delayed_unpulled[0] = b;

  wire [1:0] qa[0:1];
  child_unpulled ua (
      .a(a),
      .b(b),
      .o(qa[0])
  );

  initial begin
    #5;
    `checkb(forced_unpulled[0], 1'b1);
    `checkb(delayed_unpulled[0], 1'b1);
    `checkb(qa[0][0], 1'b1);
    `checkb(forced, 2'b11);
    `checkb(delayed, 2'b11);
    `checkb(q, 2'b11);
    force forced[0] = f;
    force forced_unpulled[0] = f;
    b = 1'b0;
    #5;
    `checkb(forced, 2'b10);
    `checkb(delayed, 2'b10);
    `checkb(q, 2'b10);
    `checkb(forced_unpulled[0], 1'b0);
    `checkb(delayed_unpulled[0], 1'b0);
    `checkb(qa[0][0], 1'b0);
    release forced[0];
    release forced_unpulled[0];
    b = 1'b1;
    #5;
    `checkb(forced, 2'b11);
    `checkb(delayed, 2'b11);
    `checkb(q, 2'b11);
    `checkb(forced_unpulled[0], 1'b1);
    `checkb(delayed_unpulled[0], 1'b1);
    `checkb(qa[0][0], 1'b1);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
