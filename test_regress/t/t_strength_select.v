// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// Drivers of strengths of constant bits of a net, directly or through a port connected to them,
// resolve with the other drivers of those bits (IEEE 1800-2023 28.11)

// A pull of the bits of an input port, coerced to inout
module pull_leaf (
    input wire [3:0] p,
    output wire [3:0] seen
);
  // verilator lint_off ASSIGNIN
  assign (pull0, pull1) p = 4'b0101;
  // verilator lint_on ASSIGNIN
  assign seen = p;
endmodule

// A weak driver of a bit of an inout port
module weak_leaf (
    inout wire p
);
  assign (weak0, weak1) p = 1'b1;
endmodule

module t;
  logic en = 1'b1;
  logic [3:0] d = 4'b1100;

  // Test: a pull of a bit, against a strong driver of it, and a pull of another bit alone
  wire [1:0] n_pull;
  assign n_pull[0] = 1'b0;
  assign (pull0, pull1) n_pull[0] = 1'b1;
  assign (pull0, pull1) n_pull[1] = 1'b1;
  // Test: a pull of a bit, against a strong driver of it that may be high impedance
  wire [2:0] n_tri;
  assign n_tri[1] = en ? 1'b0 : 1'bz;
  assign (pull0, pull1) n_tri[1] = 1'b1;
  // Test: a weak driver of bits at a nonzero offset, against strong drivers of other bits
  wire [6:0] n_part;
  assign (weak0, weak1) n_part[4:2] = 3'b101;
  assign n_part[6:5] = 2'b10;
  assign n_part[3] = 1'b1;
  // Test: pulls of overlapping bits, against a strong driver of a bit
  wire [2:0] n_overlap;
  assign (pull0, pull1) n_overlap[1:0] = 2'b11;
  assign (pull0, pull1) n_overlap[2:1] = 2'b01;
  assign n_overlap[0] = 1'b0;
  // Test: ports connected to bits of a net that a strong driver drives
  wire [7:0] n_port;
  wire [3:0] seen;
  assign n_port[7:4] = 4'h9;
  assign n_port[3:0] = d;
  pull_leaf u_pull (
      .p(n_port[3:0]),
      .seen(seen)
  );
  wire [1:0] n_bit;
  assign n_bit[0] = 1'b0;
  weak_leaf u_weak (n_bit[0]);

  initial begin
    #1;
    `checkh(n_pull, 2'b10);
    `checkh(n_overlap, 3'b010);
    `checkh(n_tri[1], 1'b0);
    `checkh(n_part[6:2], 5'b10111);
    `checkh(n_port, 8'h9c);
    `checkh(seen, 4'hc);
    `checkh(n_bit[0], 1'b0);
    en = 1'b0;
    d = 4'b0011;
    #1;
    `checkh(n_tri[1], 1'b1);
    `checkh(n_port, 8'h93);
    `checkh(seen, 4'h3);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
