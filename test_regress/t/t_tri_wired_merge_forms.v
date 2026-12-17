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

module child_zport (
    input wire zi,
    input logic s,
    output logic [1:0] r
);
  wand [1:0] w;
  pulldown (w[1]);
  assign w[0] = s ? zi : 1'b1;
  assign w[0] = 1'b1;
  assign r = w;
endmodule

module child_pull_bit (
    inout wand [1:0] io
);
  pullup (io[1]);
endmodule

module child_pull_whole (
    inout wor [1:0] io
);
  pullup (io);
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

  // A driver that may drive z, of an input port left z or of a part of a concatenation
  logic zs = 1'b1;
  wire [1:0] zr;
  child_zport uz (
      .zi(1'bz),
      .s(zs),
      .r(zr)
  );
  logic ce = 1'b1;
  logic [1:0] cv = 2'b11;
  wor [2:0] cw;
  assign {cw[2], cw[0]} = ce ? cv : 'z;
  pullup (cw[1]);

  // A pull of an instance's inout port connected to the net
  wand [1:0] pbw;
  child_pull_bit upb (pbw);
  assign pbw[0] = a;
  assign pbw[0] = b;
  wor [1:0] pww;
  child_pull_whole upw (pww);
  assign pww[0] = a;
  assign pww[0] = b;

  initial begin
    #5;
    `checkb(pbw, 2'b11);
    `checkb(pww, 2'b11);
    `checkb(zr, 2'b01);
    `checkb(cw, 3'b111);
    `checkb(forced_unpulled[0], 1'b1);
    `checkb(delayed_unpulled[0], 1'b1);
    `checkb(qa[0][0], 1'b1);
    `checkb(forced, 2'b11);
    `checkb(delayed, 2'b11);
    `checkb(q, 2'b11);
    force forced[0] = f;
    zs = 1'b0;
    cv = 2'b01;
    force forced_unpulled[0] = f;
    b = 1'b0;
    #5;
    `checkb(forced, 2'b10);
    `checkb(delayed, 2'b10);
    `checkb(q, 2'b10);
    `checkb(forced_unpulled[0], 1'b0);
    `checkb(zr, 2'b01);
    `checkb(cw, 3'b011);
    `checkb(pbw, 2'b10);
    `checkb(pww, 2'b11);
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
