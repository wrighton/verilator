// DESCRIPTION: Verilator: Verilog Test module
//
// This file ONLY is placed under the Creative Commons Public Domain.
// SPDX-FileCopyrightText: 2026 Meta Platforms, Inc. and affiliates
// SPDX-License-Identifier: CC0-1.0

// verilog_format: off
`define stop $stop
`define checkh(gotv,expv) do if ((gotv) !== (expv)) begin $write("%%Error: %s:%0d:  got='h%x exp='h%x\n", `__FILE__,`__LINE__, (gotv), (expv)); `stop; end while(0);
// verilog_format: on

// An input port its module drives, not coerced to an inout as an instance connects it to a
// variable, drives the net another instance connects it to, which has no other driver (IEEE
// 1800-2023 23.3.3.1, 23.3.3.7), whether or not a case comparison reads the port through a
// hierarchical reference (TEST_READ). Bits of such a port its module does not drive stay z, as
// a case comparison in the module sees.

module sub (
    input wire [6:0] r,
    output logic hit
);
  logic [6:0] src = 7'h2a;
  assign r = src;
  always_comb hit = (r === 7'h2a);
endmodule

module mid;
  logic [6:0] v = 7'h11;
  wire [6:0] n = 'z;
  logic h1, h2;
  sub a (.r(v), .hit(h1));
  sub b (.r(n), .hit(h2));
endmodule

module subp (
    input wire [3:0] r,
    output logic hit
);
  assign r[1:0] = 2'b01;
  always_comb hit = (r === 4'bzz01);
endmodule

module midp;
  logic [3:0] v = 4'h9;
  wire [3:0] n;
  logic h1, h2;
  subp a (.r(v), .hit(h1));
  subp b (.r(n), .hit(h2));
endmodule

module t;
  mid m ();
  midp p ();
  initial begin
    #1;
    `checkh(m.n, 7'h2a);
    `checkh(m.h2, 1'b1);
    `checkh(p.h2, 1'b1);
`ifdef TEST_READ
    `checkh(m.b.r === 7'h2a, 1'b1);
`endif
    m.b.src = 7'h15;
    #1;
    `checkh(m.n, 7'h15);
    $write("*-* All Finished *-*\n");
    $finish;
  end
endmodule
